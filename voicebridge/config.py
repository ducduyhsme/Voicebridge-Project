from __future__ import annotations

import os
import tempfile
from dataclasses import dataclass, field, asdict
from typing import Any, Dict, Optional

from dotenv import load_dotenv

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP_DIR = os.path.join(BASE_DIR, "tmp")
os.makedirs(TMP_DIR, exist_ok=True)

# Redirect all Python temp files onto the project drive (e.g. F:) so C: is never touched.
os.environ["TEMP"] = TMP_DIR
os.environ["TMP"] = TMP_DIR
tempfile.tempdir = TMP_DIR

_ENV_PRIMARY = os.path.join(BASE_DIR, ".env")
_ENV_FALLBACK = r"c:\Users\Duy\Documents\Voicebridge Project\.env"
if os.path.isfile(_ENV_PRIMARY):
    load_dotenv(_ENV_PRIMARY)
elif os.path.isfile(_ENV_FALLBACK):
    load_dotenv(_ENV_FALLBACK)


@dataclass
class Settings:
    port: Optional[str] = None
    baud: int = 2_000_000
    sim_mode: bool = False

    stt_engine: str = "auto"          # "auto" (Google -> Whisper), "google", "whisper"
    translate_engine: str = "argos"   # "argos" (~34 ms offline), "mymemory", "auto"
    tts_engine: str = "auto"          # "auto", "pyttsx3" (auto-routes VI->google_tts), "google_tts", "fish_audio"
    tts_voice: str = "zira"           # "zira" or "david" (for pyttsx3 English)
    tts_rate: int = 160

    direction: str = "vi2en"          # "vi2en" or "en2vi"
    mode: str = "ptt"                 # "ptt" or "vad" (synced with Basys 3 SW1)
    noise_filter: bool = True         # synced with Basys 3 SW3
    volume: float = 0.45

    vad_snr_db: float = 12.0
    vad_silence_sec: float = 0.55
    vad_min_speech_sec: float = 0.35
    vad_max_speech_sec: float = 12.0
    vad_preroll_sec: float = 0.35

    lcd_mode: str = "en_2line"        # "en_2line" or "bilingual"
    preload_whisper: bool = False

    http_host: str = "127.0.0.1"
    http_port: int = 8000
    recordings_dir: str = field(default_factory=lambda: os.path.join(BASE_DIR, "recordings"))
    mymemory_email: Optional[str] = field(default_factory=lambda: os.getenv("MYMEMORY_EMAIL") or None)
    fish_audio_api_key: Optional[str] = field(default_factory=lambda: os.getenv("FISH_AUDIO_API_KEY") or None)
    fish_audio_model: str = field(default_factory=lambda: os.getenv("FISH_AUDIO_MODEL") or "s3-pro")
    fish_audio_reference_id: Optional[str] = field(default_factory=lambda: os.getenv("FISH_AUDIO_REFERENCE_ID") or None)

    def to_public_dict(self) -> Dict[str, Any]:
        d = asdict(self)
        d.pop("mymemory_email", None)
        d.pop("fish_audio_api_key", None)
        d["mymemory_email_configured"] = bool(self.mymemory_email)
        d["fish_audio_configured"] = bool(self.fish_audio_api_key)
        return d

    def update_from_dict(self, patch: Dict[str, Any]) -> Dict[str, Any]:
        allowed = {
            "stt_engine": ("auto", "google", "whisper"),
            "translate_engine": ("argos", "mymemory", "auto"),
            "tts_engine": ("auto", "pyttsx3", "google_tts", "fish_audio"),
            "tts_voice": ("zira", "david"),
            "direction": ("vi2en", "en2vi"),
            "mode": ("ptt", "vad"),
            "lcd_mode": ("en_2line", "bilingual"),
        }
        updated: Dict[str, Any] = {}
        for k, v in patch.items():
            if k in allowed and isinstance(v, str) and v in allowed[k]:
                setattr(self, k, v)
                updated[k] = v
            elif k == "fish_audio_model" and isinstance(v, str) and v.strip():
                self.fish_audio_model = v.strip()
                updated[k] = self.fish_audio_model
            elif k == "fish_audio_reference_id" and isinstance(v, str):
                self.fish_audio_reference_id = v.strip() or None
                updated[k] = self.fish_audio_reference_id
            elif k == "noise_filter" and isinstance(v, bool):
                self.noise_filter = v
                updated[k] = v
            elif k == "volume":
                self.volume = max(0.05, min(1.0, float(v)))
                updated[k] = self.volume
            elif k == "tts_rate":
                self.tts_rate = max(100, min(260, int(v)))
                updated[k] = self.tts_rate
            elif k == "vad_snr_db":
                self.vad_snr_db = max(4.0, min(30.0, float(v)))
                updated[k] = self.vad_snr_db
            elif k == "vad_silence_sec":
                self.vad_silence_sec = max(0.25, min(2.0, float(v)))
                updated[k] = self.vad_silence_sec
        return updated
