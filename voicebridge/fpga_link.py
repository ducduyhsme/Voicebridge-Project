from __future__ import annotations

import threading
import time
from dataclasses import dataclass
from typing import Callable, Optional

import numpy as np
import serial
from serial.tools import list_ports

from .dsp import FS_FPGA, to_lcd_ascii

FIFO_DEPTH = 8192
CREDIT_SAMPLES = 256
INITIAL_SAMPLES = FIFO_DEPTH - 2 * CREDIT_SAMPLES  # 7680
CREDIT_BYTE = 0x4B
CMD_FLUSH = b"\x7f\x7f"
CMD_LCD = 0x7E
CMD_STATUS = 0x7C
CMD_LATENCY = 0x7B


def find_basys3_port() -> Optional[str]:
    """Auto-detect Digilent Basys 3 FTDI USB Serial Port (VID=0x0403, PID=0x6010)."""
    ports = list(list_ports.comports())
    for p in ports:
        if p.vid == 0x0403 and p.pid == 0x6010:
            return p.device
    for p in ports:
        desc = (p.description or "").lower()
        if "usb serial" in desc or "ftdi" in desc:
            return p.device
    return None


@dataclass
class HwTelemetry:
    btn_u: bool = False
    btn_d: bool = False
    btn_l: bool = False
    btn_r: bool = False
    sw1_vad: bool = False
    sw2_en2vi: bool = False
    sw3_nr: bool = True
    lcd_ok: bool = False
    lcd_addr_3f: bool = False
    mic_overflow: bool = False

    def to_dict(self) -> dict:
        return {
            "btn_u": self.btn_u,
            "btn_d": self.btn_d,
            "btn_l": self.btn_l,
            "btn_r": self.btn_r,
            "sw1_vad": self.sw1_vad,
            "sw2_en2vi": self.sw2_en2vi,
            "sw3_nr": self.sw3_nr,
            "lcd_ok": self.lcd_ok,
            "lcd_addr": "0x3F" if self.lcd_addr_3f else "0x27",
            "mic_overflow": self.mic_overflow,
        }


def pack_audio_samples(pcm16: np.ndarray, volume: float = 0.45) -> np.ndarray:
    """Pack mono int16 samples into (N, 3) self-syncing UART frames."""
    x = np.clip(np.round(np.asarray(pcm16, dtype=np.float64) * volume), -32768, 32767).astype(np.int32)
    v = (x << 5) & 0x1FFFFF
    out = np.empty((len(v), 3), dtype=np.uint8)
    out[:, 0] = 0x80 | (v >> 14)
    out[:, 1] = (v >> 7) & 0x7F
    out[:, 2] = v & 0x7F
    return out


def encode_lcd_command(line0: str, line1: str) -> bytes:
    """Encode 0x7E + 32 printable ASCII bytes (0x20..0x7D)."""
    l0 = to_lcd_ascii(line0)[:16].ljust(16)
    l1 = to_lcd_ascii(line1)[:16].ljust(16)
    payload = (l0 + l1).encode("ascii", errors="replace")
    safe = bytes(b if 0x20 <= b <= 0x7D else 0x20 for b in payload)
    return bytes([CMD_LCD]) + safe


def encode_status_command(state: int, vad_active: bool = False, dir_en2vi: bool = False) -> bytes:
    b = (int(state) & 0x07) | (0x08 if vad_active else 0) | (0x10 if dir_en2vi else 0)
    return bytes([CMD_STATUS, b & 0x7F])


def encode_latency_command(seconds: Optional[float]) -> bytes:
    if seconds is None or seconds <= 0:
        return bytes([CMD_LATENCY, 0, 0])
    total_cs = min(int(round(seconds * 100.0)), 9999)
    sec = min(total_cs // 100, 99)
    csec = total_cs % 100
    return bytes([CMD_LATENCY, sec & 0x7F, csec & 0x7F])


class FpgaUartParser:
    """Parses FPGA -> laptop stream: 3-byte mic samples + 0x4B credit + telemetry bytes."""

    def __init__(self) -> None:
        self.st = 0
        self.b0 = 0
        self.b1 = 0

    def resync(self) -> None:
        self.st = 0

    def feed(self, data: bytes):
        samples = []
        credits = 0
        telem0 = []
        telem1 = []
        st = self.st
        b0 = self.b0
        b1 = self.b1
        for b in data:
            if b & 0x80:
                b0 = b & 0x7F
                st = 1
            elif st == 1:
                b1 = b
                st = 2
            elif st == 2:
                v = (b0 << 14) | (b1 << 7) | b
                samples.append(v - (1 << 21) if (v & 0x100000) else v)
                st = 0
            elif b == CREDIT_BYTE:
                credits += 1
            elif (b & 0xC0) == 0x00:
                telem0.append(b & 0x3F)
            elif (b & 0xF0) == 0x60:
                telem1.append(b & 0x0F)
        self.st, self.b0, self.b1 = st, b0, b1
        return np.asarray(samples, dtype=np.int32), credits, telem0, telem1


class FpgaLink:
    """Full-duplex 2 Mbaud FTDI USB-UART link to Basys 3 with auto-reconnect."""

    def __init__(
        self,
        port: Optional[str] = None,
        baud: int = 2_000_000,
        on_samples: Optional[Callable[[np.ndarray], None]] = None,
        on_telemetry: Optional[Callable[[HwTelemetry, HwTelemetry], None]] = None,
        on_connection: Optional[Callable[[bool, Optional[str]], None]] = None,
    ) -> None:
        self._explicit_port = port
        self._baud = int(baud)
        self._on_samples = on_samples
        self._on_telemetry = on_telemetry
        self._on_connection = on_connection

        self.port_name: Optional[str] = port
        self.connected: bool = False
        self.telemetry = HwTelemetry()
        self.rx_bytes_total: int = 0
        self.rx_samples_total: int = 0

        self._ser: Optional[serial.Serial] = None
        self._tx_lock = threading.Lock()
        self._credit_cond = threading.Condition()
        self._credits: int = 0
        self._parser = FpgaUartParser()
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self._has_initial_telem0 = False

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop.clear()
        self._thread = threading.Thread(target=self._rx_loop, name="vb-fpga-rx", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        with self._credit_cond:
            self._credit_cond.notify_all()
        if self._thread:
            self._thread.join(timeout=2.0)
        self._close_serial()

    def _close_serial(self) -> None:
        with self._tx_lock:
            if self._ser is not None:
                try:
                    self._ser.close()
                except Exception:
                    pass
                self._ser = None
        if self.connected:
            self.connected = False
            if self._on_connection:
                self._on_connection(False, self.port_name)

    def _write_bytes(self, data: bytes) -> bool:
        with self._tx_lock:
            if self._ser is None or not self._ser.is_open:
                return False
            try:
                self._ser.write(data)
                return True
            except Exception:
                return False

    def send_flush(self) -> None:
        self._write_bytes(CMD_FLUSH)

    def send_lcd(self, line0: str, line1: str) -> None:
        self._write_bytes(encode_lcd_command(line0, line1))

    def send_status(self, state: int, vad_active: bool = False, dir_en2vi: bool = False) -> None:
        self._write_bytes(encode_status_command(state, vad_active, dir_en2vi))

    def send_latency(self, seconds: Optional[float]) -> None:
        self._write_bytes(encode_latency_command(seconds))

    def play_pcm48k(
        self,
        pcm16: np.ndarray,
        volume: float = 0.45,
        cancel_event: Optional[threading.Event] = None,
    ) -> bool:
        """Stream mono int16 @ 48828 Hz audio to Basys 3 using credit flow control."""
        if pcm16.size == 0 or not self.connected:
            return False
        frames = pack_audio_samples(pcm16, volume)
        n = len(frames)

        with self._credit_cond:
            self._credits = 0
        self.send_flush()
        time.sleep(0.06)

        sent = 0
        allowed = INITIAL_SAMPLES
        last_credit_ts = time.monotonic()

        while sent < n and not self._stop.is_set() and self.connected:
            if cancel_event and cancel_event.is_set():
                self.send_flush()
                return False

            if sent < allowed:
                chunk_end = min(allowed, n, sent + CREDIT_SAMPLES)
                ok = self._write_bytes(frames[sent:chunk_end].tobytes())
                if not ok:
                    return False
                sent = chunk_end
                continue

            with self._credit_cond:
                if self._credits > 0:
                    got = self._credits
                    self._credits = 0
                    allowed += got * CREDIT_SAMPLES
                    last_credit_ts = time.monotonic()
                else:
                    self._credit_cond.wait(timeout=0.05)

            if time.monotonic() - last_credit_ts > 2.5:
                return False

        # Wait for FPGA FIFO tail playback to finish
        outstanding = max(sent - (allowed - INITIAL_SAMPLES), 0)
        tail_wait = outstanding / FS_FPGA + 0.18
        end_ts = time.monotonic() + tail_wait
        while time.monotonic() < end_ts and not self._stop.is_set():
            if cancel_event and cancel_event.is_set():
                self.send_flush()
                return False
            time.sleep(0.02)
        return True

    def _apply_telem0(self, val: int) -> None:
        old = HwTelemetry(**self.telemetry.__dict__)
        self.telemetry.btn_u = bool(val & 0x01)
        self.telemetry.btn_d = bool(val & 0x02)
        self.telemetry.btn_l = bool(val & 0x04)
        self.telemetry.btn_r = bool(val & 0x08)
        self.telemetry.sw1_vad = bool(val & 0x10)
        self.telemetry.sw2_en2vi = bool(val & 0x20)
        if not self._has_initial_telem0:
            self._has_initial_telem0 = True
            old = HwTelemetry(**self.telemetry.__dict__)
        if self._on_telemetry:
            self._on_telemetry(old, HwTelemetry(**self.telemetry.__dict__))

    def _apply_telem1(self, val: int) -> None:
        old = HwTelemetry(**self.telemetry.__dict__)
        self.telemetry.lcd_ok = bool(val & 0x01)
        self.telemetry.lcd_addr_3f = bool(val & 0x02)
        self.telemetry.sw3_nr = bool(val & 0x04)
        self.telemetry.mic_overflow = bool(val & 0x08)
        if self._on_telemetry:
            self._on_telemetry(old, HwTelemetry(**self.telemetry.__dict__))

    def _rx_loop(self) -> None:
        while not self._stop.is_set():
            if self._ser is None or not self._ser.is_open:
                port = self._explicit_port or find_basys3_port()
                if not port:
                    time.sleep(1.5)
                    continue
                try:
                    ser = serial.Serial(port, self._baud, timeout=0.05, write_timeout=2.0)
                    if hasattr(ser, "set_buffer_size"):
                        try:
                            ser.set_buffer_size(rx_size=1 << 20, tx_size=1 << 18)
                        except Exception:
                            pass
                    ser.reset_input_buffer()
                    with self._tx_lock:
                        self._ser = ser
                    self.port_name = port
                    self.connected = True
                    self._has_initial_telem0 = False
                    self._parser.resync()
                    if self._on_connection:
                        self._on_connection(True, port)
                except Exception:
                    self.connected = False
                    time.sleep(2.0)
                    continue

            try:
                waiting = self._ser.in_waiting if self._ser else 0
                raw = self._ser.read(waiting or 512) if self._ser else b""
            except Exception:
                self._close_serial()
                time.sleep(1.5)
                continue

            if not raw:
                continue

            self.rx_bytes_total += len(raw)
            samples, credits, t0_list, t1_list = self._parser.feed(raw)
            if credits:
                with self._credit_cond:
                    self._credits += credits
                    self._credit_cond.notify_all()
            for v in t0_list:
                self._apply_telem0(v)
            for v in t1_list:
                self._apply_telem1(v)
            if samples.size > 0:
                self.rx_samples_total += int(samples.size)
                if self._on_samples:
                    self._on_samples(samples)


class MockFpgaLink:
    """In-memory mock of FpgaLink for --sim testing without physical Basys 3."""

    def __init__(self, on_connection: Optional[Callable[[bool, Optional[str]], None]] = None, **kwargs) -> None:
        self.port_name = "SIM"
        self.connected = True
        self.telemetry = HwTelemetry(lcd_ok=True, lcd_addr_3f=False, sw3_nr=True)
        self.rx_bytes_total = 0
        self.rx_samples_total = 0
        self.last_lcd = ("VoiceBridge 2026", "Ready - Basys 3 ")
        self.last_status = (0, False, False)
        self.last_latency: Optional[float] = None
        self.played_samples_total = 0
        self._on_connection = on_connection

    def start(self) -> None:
        if self._on_connection:
            self._on_connection(True, "SIM")

    def stop(self) -> None:
        self.connected = False

    def send_flush(self) -> None:
        pass

    def send_lcd(self, line0: str, line1: str) -> None:
        self.last_lcd = (to_lcd_ascii(line0)[:16].ljust(16), to_lcd_ascii(line1)[:16].ljust(16))

    def send_status(self, state: int, vad_active: bool = False, dir_en2vi: bool = False) -> None:
        self.last_status = (state, vad_active, dir_en2vi)

    def send_latency(self, seconds: Optional[float]) -> None:
        self.last_latency = seconds

    def play_pcm48k(
        self,
        pcm16: np.ndarray,
        volume: float = 0.45,
        cancel_event: Optional[threading.Event] = None,
    ) -> bool:
        self.played_samples_total += int(pcm16.size)
        return True
