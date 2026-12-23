from __future__ import annotations

import asyncio
import math
import queue
import threading
import time
from collections import deque
from dataclasses import asdict, dataclass
from typing import Any, Callable, Deque, Dict, List, Optional

import numpy as np

from .ai_pipeline import AIPipeline
from .config import Settings
from .dsp import FS_FPGA, FS_FPGA_INT, preprocess_for_stt
from .fpga_link import FpgaLink, HwTelemetry, MockFpgaLink
from .lcd_scroller import LcdScroller
from .vad import AdaptiveVAD

STATE_IDLE = 0
STATE_LISTENING = 1
STATE_TRANSLATING = 2
STATE_PLAYING = 3
STATE_ERROR = 4

STATE_LABELS = {
    STATE_IDLE: "IDLE",
    STATE_LISTENING: "LISTENING",
    STATE_TRANSLATING: "TRANSLATING",
    STATE_PLAYING: "PLAYING",
    STATE_ERROR: "ERROR",
}


@dataclass
class HistoryEntry:
    id: int
    timestamp: str
    direction: str
    source_text: str
    translated_text: str
    stt_engine: str
    translate_engine: str
    tts_engine: str
    stt_ms: float
    translate_ms: float
    tts_ms: float
    resample_ms: float
    total_ms: float
    snr_before_db: float
    snr_after_db: float
    mp3_filename: Optional[str]


class VoiceBridgeEngine:
    """Orchestrates Basys 3 I2S/UART, adaptive VAD, DSP, AI pipeline, LCD & Web UI."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.ai = AIPipeline(settings)
        self.vad = AdaptiveVAD(
            fs=FS_FPGA,
            snr_db=settings.vad_snr_db,
            silence_sec=settings.vad_silence_sec,
            min_speech_sec=settings.vad_min_speech_sec,
            max_speech_sec=settings.vad_max_speech_sec,
            preroll_sec=settings.vad_preroll_sec,
        )

        if settings.sim_mode:
            self.fpga = MockFpgaLink(on_connection=self._on_connection)
        else:
            self.fpga = FpgaLink(
                port=settings.port,
                baud=settings.baud,
                on_samples=self._on_samples,
                on_telemetry=self._on_telemetry,
                on_connection=self._on_connection,
            )

        self.lcd = LcdScroller(send_fn=self._send_lcd_and_notify, interval_sec=0.5)

        self._lock = threading.Lock()
        self._state = STATE_IDLE
        self._last_error: str = ""
        self._manual_recording = False
        self._manual_chunks: List[np.ndarray] = []
        self._cancel_play = threading.Event()
        self._job_q: "queue.Queue[Optional[tuple]]" = queue.Queue()
        self._worker_thread: Optional[threading.Thread] = None

        self.history: Deque[HistoryEntry] = deque(maxlen=50)
        self._recent_latencies_s: Deque[float] = deque(maxlen=5)
        self._last_audio_48k: Optional[np.ndarray] = None
        self._last_entry: Optional[HistoryEntry] = None
        self._next_id = 1
        self._last_vu_emit = 0.0

        self._listeners: List[Callable[[Dict[str, Any]], None]] = []
        self._loop: Optional[asyncio.AbstractEventLoop] = None

    def bind_event_loop(self, loop: asyncio.AbstractEventLoop) -> None:
        self._loop = loop

    def add_listener(self, cb: Callable[[Dict[str, Any]], None]) -> None:
        with self._lock:
            self._listeners.append(cb)

    def remove_listener(self, cb: Callable[[Dict[str, Any]], None]) -> None:
        with self._lock:
            if cb in self._listeners:
                self._listeners.remove(cb)

    def _emit(self, payload: Dict[str, Any]) -> None:
        with self._lock:
            listeners = list(self._listeners)
        for cb in listeners:
            try:
                cb(payload)
            except Exception:
                pass

    def _send_lcd_and_notify(self, line0: str, line1: str) -> None:
        self.fpga.send_lcd(line0, line1)
        self._emit({"type": "lcd", "line0": line0, "line1": line1})

    def _set_state(self, st: int, error: str = "") -> None:
        with self._lock:
            self._state = st
            self._last_error = error
        self.fpga.send_status(
            state=st,
            vad_active=(self.settings.mode == "vad"),
            dir_en2vi=(self.settings.direction == "en2vi"),
        )
        self._emit({"type": "status", "state": STATE_LABELS.get(st, "IDLE"), "error": error})

    def start(self) -> None:
        self.ai.preload_argos()
        if self.settings.preload_whisper:
            threading.Thread(target=self.ai.preload_whisper, name="vb-whisper-load", daemon=True).start()
        self._worker_thread = threading.Thread(target=self._worker_loop, name="vb-pipeline", daemon=True)
        self._worker_thread.start()
        self.lcd.start()
        self.fpga.start()
        self.lcd.show_static("VoiceBridge 2026", "Ready - Basys 3")
        self._set_state(STATE_IDLE)

    def stop(self) -> None:
        self._cancel_play.set()
        self._job_q.put(None)
        self.lcd.stop()
        self.fpga.stop()
        self.ai.stop()
        if self._worker_thread:
            self._worker_thread.join(timeout=2.0)

    def get_snapshot(self) -> Dict[str, Any]:
        l0, l1 = self.lcd.current_lines
        avg_lat = round(sum(self._recent_latencies_s) / len(self._recent_latencies_s), 2) if self._recent_latencies_s else None
        return {
            "type": "snapshot",
            "state": STATE_LABELS.get(self._state, "IDLE"),
            "error": self._last_error,
            "recording": self._manual_recording,
            "connected": self.fpga.connected,
            "port": self.fpga.port_name,
            "hw": self.fpga.telemetry.to_dict(),
            "settings": self.settings.to_public_dict(),
            "lcd": {"line0": l0, "line1": l1},
            "audio": {
                "rms": round(self.vad.last_rms, 4),
                "noise_rms": round(self.vad.noise_rms, 4),
                "snr_db": self.vad.last_snr_db,
                "vad_speech": self.vad.in_speech,
            },
            "avg_latency_5_s": avg_lat,
            "latest": asdict(self._last_entry) if self._last_entry else None,
            "history": [asdict(e) for e in list(self.history)[:15]],
        }

    def update_config(self, patch: Dict[str, Any]) -> Dict[str, Any]:
        updated = self.settings.update_from_dict(patch)
        self.vad.snr_db = self.settings.vad_snr_db
        self.vad.silence_sec = self.settings.vad_silence_sec
        self.fpga.send_status(
            state=self._state,
            vad_active=(self.settings.mode == "vad"),
            dir_en2vi=(self.settings.direction == "en2vi"),
        )
        self._emit({"type": "config", "settings": self.settings.to_public_dict()})
        return updated

    # ---- Hardware callbacks ----
    def _on_connection(self, connected: bool, port: Optional[str]) -> None:
        if connected:
            self.lcd.show_static("VoiceBridge 2026", "Ready - Basys 3")
            self.fpga.send_status(
                self._state,
                vad_active=(self.settings.mode == "vad"),
                dir_en2vi=(self.settings.direction == "en2vi"),
            )
        self._emit({"type": "connection", "connected": connected, "port": port})

    def _on_telemetry(self, old: HwTelemetry, new: HwTelemetry) -> None:
        # SW1 toggles Hands-Free VAD vs PTT
        if new.sw1_vad != old.sw1_vad:
            self.settings.mode = "vad" if new.sw1_vad else "ptt"
            self.vad.reset_utterance()
        # SW2 toggles VI->EN vs EN->VI
        if new.sw2_en2vi != old.sw2_en2vi:
            self.settings.direction = "en2vi" if new.sw2_en2vi else "vi2en"
        # SW3 toggles spectral noise filter
        if new.sw3_nr != old.sw3_nr:
            self.settings.noise_filter = new.sw3_nr

        # BTNU press/release = Push-To-Talk
        if new.btn_u and not old.btn_u:
            self._start_manual_record()
        elif not new.btn_u and old.btn_u:
            self._stop_manual_record()

        # BTND press = Toggle record
        if new.btn_d and not old.btn_d:
            if self._manual_recording:
                self._stop_manual_record()
            else:
                self._start_manual_record()

        # BTNL press = Swap direction
        if new.btn_l and not old.btn_l:
            new_dir = "en2vi" if self.settings.direction == "vi2en" else "vi2en"
            self.update_config({"direction": new_dir})
            self.lcd.show_static("Direction:", "VI -> EN" if new_dir == "vi2en" else "EN -> VI")

        # BTNR press = Replay last output
        if new.btn_r and not old.btn_r:
            self.replay_last()

        self._emit({"type": "hw", "hw": new.to_dict(), "settings": self.settings.to_public_dict()})

    def _on_samples(self, samples: np.ndarray) -> None:
        if self._manual_recording:
            self._manual_chunks.append(samples)

        events = self.vad.feed(samples)
        if self.settings.mode == "vad" and not self._manual_recording:
            for ev, utt in events:
                if ev == "start":
                    self._cancel_play.set()
                    self._set_state(STATE_LISTENING)
                    self.lcd.show_static("Listening...", "Speak now (VAD)")
                elif ev == "end" and utt is not None:
                    self._job_q.put(("utterance", utt, self.vad.get_noise_profile_samples()))
                elif ev == "cancel":
                    self._set_state(STATE_IDLE)

        now = time.monotonic()
        if now - self._last_vu_emit >= 0.08:
            self._last_vu_emit = now
            self._emit({
                "type": "vu",
                "rms": round(self.vad.last_rms, 4),
                "noise_rms": round(self.vad.noise_rms, 4),
                "snr_db": self.vad.last_snr_db,
                "vad_speech": self.vad.in_speech or self._manual_recording,
            })

    def start_manual_record(self) -> None:
        self._start_manual_record()

    def stop_manual_record(self) -> None:
        self._stop_manual_record()

    def _start_manual_record(self) -> None:
        self._cancel_play.set()
        self.vad.set_muted(True)
        self._manual_chunks = []
        self._manual_recording = True
        self._set_state(STATE_LISTENING)
        self._emit({"type": "recording", "recording": True})
        self.lcd.show_static("Listening...", "Release / Stop")

    def _stop_manual_record(self) -> None:
        if not self._manual_recording:
            return
        self._manual_recording = False
        self._emit({"type": "recording", "recording": False})
        chunks = self._manual_chunks
        self._manual_chunks = []
        if chunks:
            utt = np.concatenate(chunks)
            self._job_q.put(("utterance", utt, self.vad.get_noise_profile_samples()))
        else:
            self.vad.set_muted(False, cooldown_sec=0.1)
            self._set_state(STATE_IDLE)

    # ---- Public test / UI actions ----
    def replay_last(self) -> bool:
        if self._last_audio_48k is None:
            return False
        self._job_q.put(("replay", self._last_audio_48k, self._last_entry))
        return True

    def test_lcd(self, line0: str, line1: str) -> None:
        self.lcd.show_static(line0, line1)

    def test_tone_to_fpga(self, freq_hz: float = 440.0, duration_s: float = 0.6) -> None:
        n = int(round(FS_FPGA_INT * duration_s))
        t = np.arange(n, dtype=np.float32) / float(FS_FPGA_INT)
        env = np.minimum(np.minimum(t / 0.03, (duration_s - t) / 0.05), 1.0)
        wave_i16 = (np.sin(2.0 * math.pi * freq_hz * t) * env * 22000.0).astype(np.int16)
        self._job_q.put(("tone", wave_i16, freq_hz))

    def test_text_to_fpga(self, text: str, direction: Optional[str] = None) -> Dict[str, Any]:
        """Translate typed text, show on LCD, speak on Basys 3 speaker (fast smoke test)."""
        d = direction or self.settings.direction
        src_lang, dst_lang = ("vi", "en") if d == "vi2en" else ("en", "vi")
        t0 = time.perf_counter()
        translated, tr_used = self.ai.translate(text, src=src_lang, dst=dst_lang)
        tr_ms = round((time.perf_counter() - t0) * 1000.0, 1)
        pcm_48k, mp3_name, tts_ms, res_ms, tts_used = self.ai.synthesize_to_fpga(
            translated, save_mp3=True, language=dst_lang
        )
        total_ms = round((time.perf_counter() - t0) * 1000.0, 1)

        entry = HistoryEntry(
            id=self._next_id,
            timestamp=time.strftime("%H:%M:%S"),
            direction=d,
            source_text=text,
            translated_text=translated,
            stt_engine="text-input",
            translate_engine=tr_used,
            tts_engine=tts_used,
            stt_ms=0.0,
            translate_ms=tr_ms,
            tts_ms=tts_ms,
            resample_ms=res_ms,
            total_ms=total_ms,
            snr_before_db=0.0,
            snr_after_db=0.0,
            mp3_filename=mp3_name,
        )
        self._next_id += 1
        self._record_entry(entry, pcm_48k)
        self._job_q.put(("replay", pcm_48k, entry))
        return asdict(entry)

    def _record_entry(self, entry: HistoryEntry, pcm_48k: np.ndarray) -> None:
        self._last_entry = entry
        self._last_audio_48k = pcm_48k
        self.history.appendleft(entry)
        lat_s = entry.total_ms / 1000.0
        self._recent_latencies_s.append(lat_s)
        self.fpga.send_latency(lat_s)
        avg_lat = round(sum(self._recent_latencies_s) / len(self._recent_latencies_s), 2)
        self._emit({"type": "result", "entry": asdict(entry), "avg_latency_5_s": avg_lat})

    def _worker_loop(self) -> None:
        while True:
            job = self._job_q.get()
            if job is None:
                break
            kind = job[0]
            try:
                if kind == "utterance":
                    _, utt_i32, noise_i32 = job
                    self._handle_utterance(utt_i32, noise_i32)
                elif kind == "replay":
                    _, pcm_48k, entry = job
                    self._handle_playback(pcm_48k, entry)
                elif kind == "tone":
                    _, wave_i16, freq = job
                    self._cancel_play.clear()
                    self.vad.set_muted(True)
                    self._set_state(STATE_PLAYING)
                    self.lcd.show_static("Speaker Test", f"Tone {int(freq)} Hz")
                    self.fpga.play_pcm48k(wave_i16, volume=self.settings.volume, cancel_event=self._cancel_play)
                    self.vad.set_muted(False, cooldown_sec=0.3)
                    self._set_state(STATE_IDLE)
            except Exception as exc:
                self.vad.set_muted(False, cooldown_sec=0.2)
                self._set_state(STATE_ERROR, str(exc))
                self.lcd.show_static("Error", str(exc)[:16])

    def _handle_utterance(self, utt_i32: np.ndarray, noise_i32: Optional[np.ndarray]) -> None:
        self._cancel_play.clear()
        self.vad.set_muted(True)
        self._set_state(STATE_TRANSLATING)
        self.lcd.show_static("Translating...", "Please wait")

        pcm16_16k, _, metrics = preprocess_for_stt(
            utt_i32,
            noise_samples_i32=noise_i32,
            noise_filter_enabled=self.settings.noise_filter,
        )
        res = self.ai.run_full_pipeline(pcm16_16k, direction=self.settings.direction)
        entry = HistoryEntry(
            id=self._next_id,
            timestamp=time.strftime("%H:%M:%S"),
            direction=res.direction,
            source_text=res.source_text,
            translated_text=res.translated_text,
            stt_engine=res.stt_engine,
            translate_engine=res.translate_engine,
            tts_engine=res.tts_engine,
            stt_ms=res.stt_ms,
            translate_ms=res.translate_ms,
            tts_ms=res.tts_ms,
            resample_ms=res.resample_ms,
            total_ms=res.total_ms,
            snr_before_db=metrics.get("snr_before_db", 0.0),
            snr_after_db=metrics.get("snr_after_db", 0.0),
            mp3_filename=res.mp3_filename,
        )
        self._next_id += 1
        self._record_entry(entry, res.pcm16_48k)
        self._handle_playback(res.pcm16_48k, entry)

    def _handle_playback(self, pcm_48k: np.ndarray, entry: Optional[HistoryEntry]) -> None:
        self._cancel_play.clear()
        self.vad.set_muted(True)
        self._set_state(STATE_PLAYING)
        if entry is not None:
            self.lcd.show_translation(entry.source_text, entry.translated_text, self.settings.lcd_mode)
        self.fpga.play_pcm48k(pcm_48k, volume=self.settings.volume, cancel_event=self._cancel_play)
        self.vad.set_muted(False, cooldown_sec=0.35)
        self._set_state(STATE_IDLE)
