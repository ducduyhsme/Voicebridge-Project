from __future__ import annotations

import math
import time
from collections import deque
from typing import Deque, List, Optional, Tuple

import numpy as np

from .dsp import FS_FPGA


class AdaptiveVAD:
    """Adaptive speech-band Voice Activity Detector with echo lockout."""

    def __init__(
        self,
        fs: float = FS_FPGA,
        frame_ms: float = 20.0,
        snr_db: float = 12.0,
        silence_sec: float = 0.55,
        min_speech_sec: float = 0.35,
        max_speech_sec: float = 12.0,
        preroll_sec: float = 0.35,
    ) -> None:
        self.fs = float(fs)
        self.frame_len = max(128, int(round(self.fs * frame_ms / 1000.0)))
        self.snr_db = float(snr_db)
        self.silence_sec = float(silence_sec)
        self.min_speech_sec = float(min_speech_sec)
        self.max_speech_sec = float(max_speech_sec)

        preroll_frames = max(1, int(round(preroll_sec / (frame_ms / 1000.0))))
        noise_frames = max(4, int(round(0.6 / (frame_ms / 1000.0))))
        self._preroll: Deque[np.ndarray] = deque(maxlen=preroll_frames)
        self._noise_ring: Deque[np.ndarray] = deque(maxlen=noise_frames)
        self._speech_buf: List[np.ndarray] = []
        self._pending: np.ndarray = np.zeros(0, dtype=np.int32)

        self.noise_rms: float = 0.004
        self.last_rms: float = 0.0
        self.last_snr_db: float = 0.0
        self.in_speech: bool = False

        self._above_cnt: int = 0
        self._silence_frames: int = 0
        self._speech_frames: int = 0
        self._muted: bool = False
        self._mute_until: float = 0.0

        self._n_fft = 1024
        freqs = np.fft.rfftfreq(self._n_fft, d=1.0 / self.fs)
        self._band_mask = (freqs >= 150.0) & (freqs <= 3500.0)
        self._win = np.hanning(self.frame_len).astype(np.float32)

    def set_muted(self, muted: bool, cooldown_sec: float = 0.35) -> None:
        self._muted = muted
        if muted:
            self._mute_until = float("inf")
            self.reset_utterance()
        else:
            self._mute_until = time.monotonic() + cooldown_sec

    @property
    def is_muted(self) -> bool:
        return self._muted or time.monotonic() < self._mute_until

    def reset_utterance(self) -> None:
        self.in_speech = False
        self._above_cnt = 0
        self._silence_frames = 0
        self._speech_frames = 0
        self._speech_buf.clear()

    def get_noise_profile_samples(self) -> Optional[np.ndarray]:
        if not self._noise_ring:
            return None
        return np.concatenate(list(self._noise_ring))

    def _speech_band_rms(self, frame_f32: np.ndarray) -> float:
        x = frame_f32 - float(np.mean(frame_f32))
        spec = np.fft.rfft(x * self._win, n=self._n_fft)
        mag = np.abs(spec[self._band_mask])
        if mag.size == 0:
            return float(np.sqrt(np.mean(x * x) + 1e-12))
        return float(np.sqrt(np.mean(mag * mag)) / (self.frame_len * 0.5))

    def feed(self, samples_i32: np.ndarray) -> List[Tuple[str, Optional[np.ndarray]]]:
        """Feed raw 21-bit signed samples. Returns ('start', None) | ('end', utt_i32) | ('cancel', None)."""
        events: List[Tuple[str, Optional[np.ndarray]]] = []
        if samples_i32.size == 0:
            return events

        if self._pending.size > 0:
            data = np.concatenate([self._pending, np.asarray(samples_i32, dtype=np.int32)])
        else:
            data = np.asarray(samples_i32, dtype=np.int32)

        n_full = data.size // self.frame_len
        self._pending = data[n_full * self.frame_len :]
        if n_full == 0:
            return events

        frame_sec = self.frame_len / self.fs
        end_silence_frames = max(4, int(round(self.silence_sec / frame_sec)))
        min_frames = max(3, int(round(self.min_speech_sec / frame_sec)))
        max_frames = max(min_frames + 1, int(round(self.max_speech_sec / frame_sec)))

        muted = self.is_muted
        onset_thresh = max(self.noise_rms * (10.0 ** (self.snr_db / 20.0)), 0.006)
        release_thresh = max(self.noise_rms * (10.0 ** (max(4.0, self.snr_db - 5.0) / 20.0)), 0.004)

        for idx in range(n_full):
            frame_i32 = data[idx * self.frame_len : (idx + 1) * self.frame_len]
            frame_f32 = frame_i32.astype(np.float32) / float(1 << 20)
            band_rms = self._speech_band_rms(frame_f32)
            self.last_rms = band_rms
            self.last_snr_db = round(20.0 * math.log10(max(band_rms, 1e-6) / max(self.noise_rms, 1e-6)), 1)

            if muted:
                continue

            if not self.in_speech:
                self._preroll.append(frame_i32)
                if band_rms >= onset_thresh:
                    self._above_cnt += 1
                    if self._above_cnt >= 3:
                        self.in_speech = True
                        self._speech_buf = list(self._preroll)
                        self._speech_frames = len(self._speech_buf)
                        self._silence_frames = 0
                        self._above_cnt = 0
                        events.append(("start", None))
                else:
                    self._above_cnt = 0
                    self._noise_ring.append(frame_i32)
                    alpha = 0.08 if band_rms < self.noise_rms else 0.015
                    self.noise_rms = (1.0 - alpha) * self.noise_rms + alpha * max(band_rms, 0.0008)
            else:
                self._speech_buf.append(frame_i32)
                self._speech_frames += 1
                if band_rms < release_thresh:
                    self._silence_frames += 1
                else:
                    self._silence_frames = 0

                if self._silence_frames >= end_silence_frames or self._speech_frames >= max_frames:
                    utt = np.concatenate(self._speech_buf)
                    valid_frames = self._speech_frames - self._silence_frames
                    self.reset_utterance()
                    if valid_frames >= min_frames:
                        events.append(("end", utt))
                    else:
                        events.append(("cancel", None))

        return events
