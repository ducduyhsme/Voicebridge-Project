#!/usr/bin/env python3
"""
VoiceBridge 2026 — Vivado-Free Python Server Entry Point (webverilog_no_vivado)

Runs the exact VoiceBridge server from the parent directory WITHOUT modifying any
original files in Voicebridge-Project, while applying runtime stability fixes:
  1. Forces ARGOS_CHUNK_TYPE=MINISBD (fixes PyTorch 2.6+ Stanza vtb.pt crash & speeds up Argos ~10x).
  2. Auto-recovers gracefully from non-speech / short-noise captures ("Could not understand the audio")
     instead of getting stuck in red ERROR state on UI & LCD1602:
       - Filters ultra-short or low-energy false triggers before calling Google STT.
       - Applies voice-band bandpass + normalization retry (and Whisper fallback when stt=auto).
       - Briefly displays "Retry / Speak clearly" on LCD and returns cleanly to IDLE ("Ready - Basys 3").
  3. Slightly tightens Auto-VAD minimum floor (0.010) to avoid false triggers from mouse clicks / desk taps.
"""

from __future__ import annotations

import os
import sys
import tempfile
import threading
import time

# Must be set BEFORE importing argostranslate anywhere
os.environ.setdefault("ARGOS_CHUNK_TYPE", "MINISBD")

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
NO_VIVADO_DIR = os.path.dirname(SCRIPT_DIR)
VB_ROOT = os.path.dirname(NO_VIVADO_DIR)

if VB_ROOT not in sys.path:
    sys.path.insert(0, VB_ROOT)

TMP_DIR = os.path.join(NO_VIVADO_DIR, "tmp")
os.makedirs(TMP_DIR, exist_ok=True)
os.environ["TEMP"] = TMP_DIR
os.environ["TMP"] = TMP_DIR
tempfile.tempdir = TMP_DIR


def apply_runtime_fixes() -> None:
    import numpy as np
    import speech_recognition as sr

    from voicebridge.ai_pipeline import AIPipeline
    from voicebridge.dsp import FS_STT, bandpass_voice_fft, float32_to_pcm16, preprocess_for_stt
    from voicebridge.engine import STATE_IDLE, VoiceBridgeEngine
    from voicebridge.vad import AdaptiveVAD

    # 1. Tighten Auto-VAD floor slightly so quiet room clicks / taps don't false-trigger STT
    _orig_vad_feed = AdaptiveVAD.feed

    def _patched_vad_feed(self, samples_i32):
        # Keep minimum noise floor >= 0.0016 so 12 dB SNR threshold doesn't fire on tiny 0.006 clicks
        if self.noise_rms < 0.0016:
            self.noise_rms = 0.0016
        return _orig_vad_feed(self, samples_i32)

    AdaptiveVAD.feed = _patched_vad_feed  # type: ignore[method-assign]

    # 2. Improve Google STT resilience: retry with bandpass-cleaned + normalized audio before failing
    _orig_stt_google = AIPipeline._stt_google

    def _patched_stt_google(self, pcm16_16k: np.ndarray, language: str) -> str:
        arr = np.asarray(pcm16_16k, dtype=np.int16)
        if arr.size < int(FS_STT * 0.22):
            raise ValueError("No speech detected (audio too short)")

        x = arr.astype(np.float32) / 32768.0
        rms = float(np.sqrt(np.mean(x * x) + 1e-12))
        if rms < 0.004:
            raise ValueError("No speech detected (silence)")

        try:
            return _orig_stt_google(self, arr, language)
        except ValueError:
            # Second pass: apply voice bandpass (100-6800 Hz) + strong normalization (helps when SW3 NR is OFF)
            cleaned = bandpass_voice_fft(x, FS_STT, low_hz=100.0, high_hz=6800.0)
            cleaned_pcm = float32_to_pcm16(cleaned, normalize=True, target_peak=0.92)
            try:
                return _orig_stt_google(self, cleaned_pcm, language)
            except ValueError:
                # If user picked auto STT, let faster-whisper try offline before giving up
                if self.settings.stt_engine == "auto":
                    try:
                        return self._stt_whisper(cleaned_pcm, language)
                    except Exception:
                        pass
                raise ValueError("Could not understand the audio")

    AIPipeline._stt_google = _patched_stt_google  # type: ignore[method-assign]

    # 3. Graceful handling of non-speech / unintelligible captures in VoiceBridgeEngine
    _orig_handle_utt = VoiceBridgeEngine._handle_utterance

    def _patched_handle_utterance(self, utt_i32: np.ndarray, noise_i32=None) -> None:
        arr = np.asarray(utt_i32, dtype=np.int32)
        # Skip ultra-short false triggers (< 0.25 s at 48.8 kHz) silently
        if arr.size < 12000:
            self.vad.set_muted(False, cooldown_sec=0.15)
            self._set_state(STATE_IDLE)
            self.lcd.show_static("VoiceBridge 2026", "Ready - Basys 3")
            return

        # Pre-check speech-band energy before entering TRANSLATING
        x_f32 = arr.astype(np.float32) / float(1 << 20)
        x_f32 -= float(np.mean(x_f32))
        peak = float(np.max(np.abs(x_f32))) if x_f32.size else 0.0
        if peak < 0.008:
            self.vad.set_muted(False, cooldown_sec=0.15)
            self._set_state(STATE_IDLE)
            self.lcd.show_static("VoiceBridge 2026", "Ready - Basys 3")
            return

        try:
            _orig_handle_utt(self, utt_i32, noise_i32)
        except ValueError as exc:
            msg = str(exc)
            low = msg.lower()
            if (
                "could not understand" in low
                or "no speech" in low
                or "empty text" in low
            ):
                # Recover cleanly to IDLE instead of leaving UI & LCD stuck in red ERROR!
                print(f"[VoiceBridge] Bo qua doan khong ro giong noi: {msg}")
                self.vad.set_muted(False, cooldown_sec=0.25)
                self._set_state(STATE_IDLE)
                self.lcd.show_static("Speak clearly...", "Ready - Basys 3")

                def _restore_lcd() -> None:
                    time.sleep(1.8)
                    if self._state == STATE_IDLE and not self._manual_recording:
                        self.lcd.show_static("VoiceBridge 2026", "Ready - Basys 3")

                threading.Thread(target=_restore_lcd, name="vb-lcd-restore", daemon=True).start()
                return
            raise

    VoiceBridgeEngine._handle_utterance = _patched_handle_utterance  # type: ignore[method-assign]


def main() -> None:
    apply_runtime_fixes()
    import run_voicebridge

    run_voicebridge.main()


if __name__ == "__main__":
    main()
