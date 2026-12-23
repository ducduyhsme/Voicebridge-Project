from __future__ import annotations

import os
import queue
import re
import threading
import time
import wave
from dataclasses import dataclass
from typing import Dict, Optional, Tuple

import numpy as np
import requests
import speech_recognition as sr

from .config import Settings, TMP_DIR
from .dsp import FS_FPGA_INT, FS_STT, decode_audio_to_fpga_pcm16, pcm16_to_mp3_bytes, resample_pcm16


@dataclass
class PipelineResult:
    source_text: str
    translated_text: str
    direction: str
    stt_engine: str
    translate_engine: str
    tts_engine: str
    stt_ms: float
    translate_ms: float
    tts_ms: float
    resample_ms: float
    total_ms: float
    pcm16_48k: np.ndarray
    mp3_filename: Optional[str] = None


class _SapiTtsWorker:
    """Single-threaded Windows SAPI5 pyttsx3 worker (prevents multi-thread COM hangs)."""

    def __init__(self) -> None:
        self._q: "queue.Queue[Optional[Tuple[str, str, int, queue.Queue]]]" = queue.Queue()
        self._thread = threading.Thread(target=self._loop, name="vb-sapi-tts", daemon=True)
        self._thread.start()

    def synthesize(self, text: str, voice: str = "zira", rate: int = 160, timeout: float = 15.0) -> Tuple[np.ndarray, int]:
        reply_q: "queue.Queue[Tuple[bool, object]]" = queue.Queue(maxsize=1)
        self._q.put((text, voice, int(rate), reply_q))
        ok, payload = reply_q.get(timeout=timeout)
        if not ok:
            raise RuntimeError(str(payload))
        return payload  # type: ignore[return-value]

    def stop(self) -> None:
        self._q.put(None)

    def _loop(self) -> None:
        import pythoncom
        import pyttsx3

        pythoncom.CoInitialize()
        try:
            while True:
                item = self._q.get()
                if item is None:
                    break
                text, voice_pref, rate, reply_q = item
                tmp_wav = os.path.join(TMP_DIR, f"vb_tts_{time.time_ns()}.wav")
                try:
                    eng = pyttsx3.init()
                    eng.setProperty("rate", rate)
                    voices = eng.getProperty("voices") or []
                    chosen = None
                    for v in voices:
                        if voice_pref.lower() in (v.name or "").lower():
                            chosen = v.id
                            break
                    if chosen is None and voices:
                        chosen = voices[0].id
                    if chosen is not None:
                        eng.setProperty("voice", chosen)
                    eng.save_to_file(text, tmp_wav)
                    eng.runAndWait()
                    eng.stop()
                    del eng

                    with wave.open(tmp_wav, "rb") as w:
                        sr_hz = w.getframerate()
                        raw = w.readframes(w.getnframes())
                    pcm = np.frombuffer(raw, dtype=np.int16).copy()
                    reply_q.put((True, (pcm, sr_hz)))
                except Exception as exc:
                    reply_q.put((False, exc))
                finally:
                    if os.path.exists(tmp_wav):
                        try:
                            os.remove(tmp_wav)
                        except OSError:
                            pass
        finally:
            pythoncom.CoUninitialize()


def _split_for_mymemory(text: str, max_bytes: int = 440) -> list[str]:
    text = text.strip()
    if len(text.encode("utf-8")) <= max_bytes:
        return [text]
    parts = re.split(r"(?<=[.!?;\n])\s+", text)
    chunks: list[str] = []
    cur = ""
    for p in parts:
        cand = f"{cur} {p}".strip() if cur else p
        if len(cand.encode("utf-8")) <= max_bytes:
            cur = cand
        else:
            if cur:
                chunks.append(cur)
            cur = p
    if cur:
        chunks.append(cur)
    return chunks


def _split_for_google_tts(text: str, max_chars: int = 180) -> list[str]:
    text = " ".join(text.strip().split())
    if len(text) <= max_chars:
        return [text]
    words = text.split(" ")
    chunks: list[str] = []
    cur = ""
    for w in words:
        while len(w) > max_chars:
            if cur:
                chunks.append(cur)
                cur = ""
            chunks.append(w[:max_chars])
            w = w[max_chars:]
        cand = f"{cur} {w}".strip() if cur else w
        if len(cand) <= max_chars:
            cur = cand
        else:
            if cur:
                chunks.append(cur)
            cur = w
    if cur:
        chunks.append(cur)
    return chunks


class AIPipeline:
    """STT (Google / faster-whisper) -> Translate (Argos / MyMemory) -> TTS (SAPI5 / Google TTS / Fish Audio)."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self._argos_lock = threading.Lock()
        self._argos_translators: Dict[Tuple[str, str], object] = {}
        self._whisper_lock = threading.Lock()
        self._whisper_model = None
        self._tts = _SapiTtsWorker()
        self._sapi_has_vi = self._detect_sapi_vietnamese()
        self.argos_ready = False
        self.whisper_ready = False

    @staticmethod
    def _detect_sapi_vietnamese() -> bool:
        try:
            import winreg

            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Speech\Voices\Tokens") as key:
                i = 0
                while True:
                    try:
                        name = winreg.EnumKey(key, i)
                        i += 1
                        if "vivn" in name.lower() or "vi-vn" in name.lower() or "vietnam" in name.lower():
                            return True
                    except OSError:
                        break
        except Exception:
            pass
        return False

    def preload_argos(self) -> None:
        """Load and warm up Argos vi->en and en->vi models (~34 ms per call after warm-up)."""
        with self._argos_lock:
            try:
                import argostranslate.translate as at

                langs = {l.code: l for l in at.get_installed_languages()}
                for src, dst in (("vi", "en"), ("en", "vi")):
                    s_lang = langs.get(src)
                    d_lang = langs.get(dst)
                    if s_lang and d_lang:
                        tr = s_lang.get_translation(d_lang)
                        if tr is not None:
                            self._argos_translators[(src, dst)] = tr
                # Warm up vi->en path so the first real utterance is instant
                tr_vi_en = self._argos_translators.get(("vi", "en"))
                if tr_vi_en is not None:
                    tr_vi_en.translate("Xin chào")  # type: ignore[attr-defined]
                self.argos_ready = bool(self._argos_translators)
            except Exception as exc:
                print(f"[VoiceBridge] Argos preload failed: {exc}")
                self.argos_ready = False

    def preload_whisper(self) -> None:
        with self._whisper_lock:
            if self._whisper_model is not None:
                return
            from faster_whisper import WhisperModel

            self._whisper_model = WhisperModel("small", device="cpu", compute_type="int8")
            self.whisper_ready = True

    def stop(self) -> None:
        self._tts.stop()

    # ---- STT ----
    def transcribe(self, pcm16_16k: np.ndarray, language: str = "vi", engine: Optional[str] = None) -> Tuple[str, str]:
        eng = engine or self.settings.stt_engine
        if eng == "google":
            return self._stt_google(pcm16_16k, language), "google"
        if eng == "whisper":
            return self._stt_whisper(pcm16_16k, language), "whisper"
        # "auto": Google Web Speech first (~500 ms), offline Whisper fallback
        try:
            return self._stt_google(pcm16_16k, language), "google"
        except (sr.RequestError, OSError, TimeoutError):
            return self._stt_whisper(pcm16_16k, language), "whisper(fallback)"

    def _stt_google(self, pcm16_16k: np.ndarray, language: str) -> str:
        lang_tag = "vi-VN" if language == "vi" else "en-US"
        rec = sr.Recognizer()
        aud = sr.AudioData(np.asarray(pcm16_16k, dtype=np.int16).tobytes(), FS_STT, 2)
        try:
            txt = rec.recognize_google(aud, language=lang_tag)
            return txt.strip()
        except sr.UnknownValueError:
            raise ValueError("Could not understand the audio")

    def _stt_whisper(self, pcm16_16k: np.ndarray, language: str) -> str:
        if self._whisper_model is None:
            self.preload_whisper()
        audio_f32 = np.asarray(pcm16_16k, dtype=np.float32) / 32768.0
        with self._whisper_lock:
            segments, _ = self._whisper_model.transcribe(  # type: ignore[union-attr]
                audio_f32,
                language=language,
                beam_size=1,
            )
            txt = " ".join(seg.text.strip() for seg in segments).strip()
        if not txt:
            raise ValueError("No speech found in the audio")
        return txt

    # ---- Translate ----
    def translate(self, text: str, src: str = "vi", dst: str = "en", engine: Optional[str] = None) -> Tuple[str, str]:
        text = text.strip()
        if not text:
            raise ValueError("Empty text for translation")
        eng = engine or self.settings.translate_engine
        if eng == "argos":
            return self._translate_argos(text, src, dst), "argos"
        if eng == "mymemory":
            return self._translate_mymemory(text, src, dst, timeout=5.0), "mymemory"
        # "auto": MyMemory fast online, Argos instant offline fallback
        try:
            return self._translate_mymemory(text, src, dst, timeout=2.5), "mymemory"
        except Exception:
            return self._translate_argos(text, src, dst), "argos(fallback)"

    def _translate_argos(self, text: str, src: str, dst: str) -> str:
        tr = self._argos_translators.get((src, dst))
        if tr is None:
            self.preload_argos()
            tr = self._argos_translators.get((src, dst))
        if tr is None:
            raise RuntimeError(f"Argos model missing for {src} -> {dst}")
        return tr.translate(text).strip()  # type: ignore[attr-defined]

    def _translate_mymemory(self, text: str, src: str, dst: str, timeout: float = 4.0) -> str:
        chunks = _split_for_mymemory(text)
        out_parts = []
        for ch in chunks:
            params = {"q": ch, "langpair": f"{src}|{dst}"}
            if self.settings.mymemory_email:
                params["de"] = self.settings.mymemory_email
            resp = requests.get("https://api.mymemory.translated.net/get", params=params, timeout=timeout)
            resp.raise_for_status()
            data = resp.json()
            if str(data.get("responseStatus")) != "200":
                raise RuntimeError(str(data.get("responseDetails")))
            out_parts.append(data["responseData"]["translatedText"].strip())
        return " ".join(out_parts)

    # ---- TTS ----
    def _tts_fish_audio(self, text: str, timeout: float = 12.0) -> bytes:
        api_key = self.settings.fish_audio_api_key
        if not api_key:
            raise RuntimeError("Missing FISH_AUDIO_API_KEY in .env")
        headers = {
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
            "model": self.settings.fish_audio_model or "s3-pro",
        }
        payload: Dict[str, object] = {
            "text": text,
            "format": "mp3",
            "latency": "balanced",
        }
        if self.settings.fish_audio_reference_id:
            payload["reference_id"] = self.settings.fish_audio_reference_id
        resp = requests.post(
            "https://api.fish.audio/v1/tts",
            headers=headers,
            json=payload,
            timeout=timeout,
        )
        if resp.status_code != 200:
            raise RuntimeError(f"Fish Audio HTTP {resp.status_code}: {resp.text[:160]}")
        if not resp.content:
            raise RuntimeError("Fish Audio returned empty audio")
        return resp.content

    def _synthesize_pyttsx3(self, text: str, save_mp3: bool) -> Tuple[np.ndarray, Optional[str], float, float]:
        t0 = time.perf_counter()
        pcm_native, native_sr = self._tts.synthesize(
            text=text,
            voice=self.settings.tts_voice,
            rate=self.settings.tts_rate,
        )
        tts_ms = (time.perf_counter() - t0) * 1000.0

        t1 = time.perf_counter()
        pcm_48k = resample_pcm16(pcm_native, native_sr, FS_FPGA_INT)
        resample_ms = (time.perf_counter() - t1) * 1000.0

        mp3_name = None
        if save_mp3 and pcm_native.size > 0:
            os.makedirs(self.settings.recordings_dir, exist_ok=True)
            mp3_name = f"vb_{int(time.time() * 1000)}.mp3"
            mp3_bytes = pcm16_to_mp3_bytes(pcm_native, native_sr, bitrate=64)
            with open(os.path.join(self.settings.recordings_dir, mp3_name), "wb") as f:
                f.write(mp3_bytes)
        return pcm_48k, mp3_name, round(tts_ms, 1), round(resample_ms, 1)

    def _synthesize_fish_audio(self, text: str, save_mp3: bool) -> Tuple[np.ndarray, Optional[str], float, float]:
        t0 = time.perf_counter()
        mp3_bytes = self._tts_fish_audio(text)
        tts_ms = (time.perf_counter() - t0) * 1000.0

        t1 = time.perf_counter()
        pcm_48k = decode_audio_to_fpga_pcm16(mp3_bytes)
        resample_ms = (time.perf_counter() - t1) * 1000.0

        mp3_name = None
        if save_mp3 and mp3_bytes:
            os.makedirs(self.settings.recordings_dir, exist_ok=True)
            mp3_name = f"vb_{int(time.time() * 1000)}.mp3"
            with open(os.path.join(self.settings.recordings_dir, mp3_name), "wb") as f:
                f.write(mp3_bytes)
        return pcm_48k, mp3_name, round(tts_ms, 1), round(resample_ms, 1)

    def _tts_google(self, text: str, language: str = "vi", timeout: float = 8.0) -> Tuple[np.ndarray, bytes]:
        lang = "vi" if language.lower().startswith("vi") else "en"
        chunks = _split_for_google_tts(text, max_chars=180)
        pcm_parts = []
        mp3_parts = []
        for ch in chunks:
            resp = requests.get(
                "https://translate.google.com/translate_tts",
                params={"ie": "UTF-8", "client": "tw-ob", "tl": lang, "q": ch},
                headers={"User-Agent": "Mozilla/5.0"},
                timeout=timeout,
            )
            if resp.status_code != 200 or not resp.content:
                raise RuntimeError(f"Google TTS HTTP {resp.status_code}")
            mp3_parts.append(resp.content)
            pcm_parts.append(decode_audio_to_fpga_pcm16(resp.content))
        pcm_48k = np.concatenate(pcm_parts).astype(np.int16, copy=False) if pcm_parts else np.zeros(0, dtype=np.int16)
        return pcm_48k, b"".join(mp3_parts)

    def _synthesize_google_tts(
        self,
        text: str,
        language: str,
        save_mp3: bool,
    ) -> Tuple[np.ndarray, Optional[str], float, float]:
        t0 = time.perf_counter()
        pcm_48k, mp3_bytes = self._tts_google(text, language=language)
        total_ms = (time.perf_counter() - t0) * 1000.0

        mp3_name = None
        if save_mp3 and mp3_bytes:
            os.makedirs(self.settings.recordings_dir, exist_ok=True)
            mp3_name = f"vb_{int(time.time() * 1000)}.mp3"
            with open(os.path.join(self.settings.recordings_dir, mp3_name), "wb") as f:
                f.write(mp3_bytes)
        return pcm_48k, mp3_name, round(total_ms, 1), 0.0

    def synthesize_to_fpga(
        self,
        text: str,
        save_mp3: bool = True,
        engine: Optional[str] = None,
        language: str = "en",
    ) -> Tuple[np.ndarray, Optional[str], float, float, str]:
        eng = engine or self.settings.tts_engine
        is_vi = language.lower().startswith("vi")

        if eng == "google_tts":
            pcm_48k, mp3_name, tts_ms, res_ms = self._synthesize_google_tts(text, language, save_mp3)
            return pcm_48k, mp3_name, tts_ms, res_ms, f"google_tts({ 'vi' if is_vi else 'en' })"

        if eng == "fish_audio":
            pcm_48k, mp3_name, tts_ms, res_ms = self._synthesize_fish_audio(text, save_mp3)
            return pcm_48k, mp3_name, tts_ms, res_ms, "fish_audio"

        if eng == "pyttsx3":
            # Windows machine has no Vietnamese SAPI5 voice: route VI automatically to Google TTS
            if is_vi and not self._sapi_has_vi:
                pcm_48k, mp3_name, tts_ms, res_ms = self._synthesize_google_tts(text, "vi", save_mp3)
                return pcm_48k, mp3_name, tts_ms, res_ms, "google_tts(vi-auto)"
            pcm_48k, mp3_name, tts_ms, res_ms = self._synthesize_pyttsx3(text, save_mp3)
            return pcm_48k, mp3_name, tts_ms, res_ms, "pyttsx3"

        # "auto": Fish Audio (if key configured) -> Google TTS for VI (or EN fallback) -> pyttsx3 for EN
        if self.settings.fish_audio_api_key:
            try:
                pcm_48k, mp3_name, tts_ms, res_ms = self._synthesize_fish_audio(text, save_mp3)
                return pcm_48k, mp3_name, tts_ms, res_ms, "fish_audio"
            except Exception:
                pass
        if is_vi and not self._sapi_has_vi:
            pcm_48k, mp3_name, tts_ms, res_ms = self._synthesize_google_tts(text, "vi", save_mp3)
            return pcm_48k, mp3_name, tts_ms, res_ms, "google_tts(vi)"
        pcm_48k, mp3_name, tts_ms, res_ms = self._synthesize_pyttsx3(text, save_mp3)
        return pcm_48k, mp3_name, tts_ms, res_ms, "pyttsx3"

    # ---- Full Pipeline ----
    def run_full_pipeline(self, pcm16_16k: np.ndarray, direction: Optional[str] = None) -> PipelineResult:
        t_start = time.perf_counter()
        d = direction or self.settings.direction
        src_lang, dst_lang = ("vi", "en") if d == "vi2en" else ("en", "vi")

        t0 = time.perf_counter()
        src_text, stt_used = self.transcribe(pcm16_16k, language=src_lang)
        stt_ms = (time.perf_counter() - t0) * 1000.0

        t1 = time.perf_counter()
        dst_text, tr_used = self.translate(src_text, src=src_lang, dst=dst_lang)
        tr_ms = (time.perf_counter() - t1) * 1000.0

        pcm_48k, mp3_name, tts_ms, res_ms, tts_used = self.synthesize_to_fpga(
            dst_text, save_mp3=True, language=dst_lang
        )
        total_ms = (time.perf_counter() - t_start) * 1000.0

        return PipelineResult(
            source_text=src_text,
            translated_text=dst_text,
            direction=d,
            stt_engine=stt_used,
            translate_engine=tr_used,
            tts_engine=tts_used,
            stt_ms=round(stt_ms, 1),
            translate_ms=round(tr_ms, 1),
            tts_ms=tts_ms,
            resample_ms=res_ms,
            total_ms=round(total_ms, 1),
            pcm16_48k=pcm_48k,
            mp3_filename=mp3_name,
        )
