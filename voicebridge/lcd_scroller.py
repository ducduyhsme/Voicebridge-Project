from __future__ import annotations

import threading
import time
from typing import Callable, List, Optional, Tuple

from .dsp import to_lcd_ascii


def wrap_lcd_lines(text: str, width: int = 16) -> List[str]:
    clean = to_lcd_ascii(text)
    if not clean:
        return [""]
    words = clean.split(" ")
    lines: List[str] = []
    cur = ""
    for w in words:
        while len(w) > width:
            if cur:
                lines.append(cur)
                cur = ""
            lines.append(w[:width])
            w = w[width:]
        if not cur:
            cur = w
        elif len(cur) + 1 + len(w) <= width:
            cur = f"{cur} {w}"
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines or [""]


def pad16(text: str) -> str:
    s = to_lcd_ascii(text)
    return s[:16].ljust(16)


class LcdScroller:
    """Manages 2x16 LCD frames and smooth scrolling for long translations."""

    def __init__(self, send_fn: Callable[[str, str], None], interval_sec: float = 0.5) -> None:
        self._send_fn = send_fn
        self._interval = interval_sec
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._wake = threading.Event()
        self._line0 = "VoiceBridge 2026"
        self._line1 = "Ready - Basys 3 "
        self._scroll_lines: List[str] = []
        self._fixed_top: Optional[str] = None
        self._scroll_idx: int = 0
        self._thread: Optional[threading.Thread] = None

    @property
    def current_lines(self) -> Tuple[str, str]:
        with self._lock:
            return self._line0, self._line1

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop.clear()
        self._thread = threading.Thread(target=self._run, name="vb-lcd-scroller", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        self._wake.set()
        if self._thread:
            self._thread.join(timeout=1.5)

    def show_static(self, line0: str, line1: str) -> None:
        l0, l1 = pad16(line0), pad16(line1)
        with self._lock:
            self._scroll_lines = []
            self._fixed_top = None
            self._scroll_idx = 0
            self._line0, self._line1 = l0, l1
        self._send_fn(l0, l1)
        self._wake.set()

    def show_translation(self, src_text: str, dst_text: str, lcd_mode: str = "en_2line") -> None:
        if lcd_mode == "bilingual":
            top = pad16(src_text)
            wrapped = wrap_lcd_lines(dst_text, 16)
            first_l1 = pad16(wrapped[0])
            with self._lock:
                self._fixed_top = top
                self._scroll_lines = wrapped if len(wrapped) > 1 else []
                self._scroll_idx = 0
                self._line0, self._line1 = top, first_l1
            self._send_fn(top, first_l1)
        else:
            wrapped = wrap_lcd_lines(dst_text, 16)
            l0 = pad16(wrapped[0])
            l1 = pad16(wrapped[1] if len(wrapped) > 1 else "")
            with self._lock:
                self._fixed_top = None
                self._scroll_lines = wrapped if len(wrapped) > 2 else []
                self._scroll_idx = 0
                self._line0, self._line1 = l0, l1
            self._send_fn(l0, l1)
        self._wake.set()

    def _run(self) -> None:
        while not self._stop.is_set():
            self._wake.wait(timeout=self._interval)
            self._wake.clear()
            if self._stop.is_set():
                break
            with self._lock:
                lines = self._scroll_lines
                if not lines:
                    continue
                if self._fixed_top is not None:
                    self._scroll_idx = (self._scroll_idx + 1) % len(lines)
                    l0 = self._fixed_top
                    l1 = pad16(lines[self._scroll_idx])
                else:
                    max_pos = max(1, len(lines) - 1)
                    self._scroll_idx = (self._scroll_idx + 1) % max_pos
                    l0 = pad16(lines[self._scroll_idx])
                    l1 = pad16(lines[self._scroll_idx + 1] if self._scroll_idx + 1 < len(lines) else "")
                self._line0, self._line1 = l0, l1
            self._send_fn(l0, l1)
            time.sleep(0.0)
