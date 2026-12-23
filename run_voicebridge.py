from __future__ import annotations

import argparse
import os
import tempfile

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
TMP_DIR = os.path.join(BASE_DIR, "tmp")
os.makedirs(TMP_DIR, exist_ok=True)
os.environ["TEMP"] = TMP_DIR
os.environ["TMP"] = TMP_DIR
tempfile.tempdir = TMP_DIR

import uvicorn

from voicebridge.config import Settings
from voicebridge.server import create_app


def main() -> None:
    ap = argparse.ArgumentParser(description="VoiceBridge 2026 — Basys 3 Live Translator Server")
    ap.add_argument("--port", help="COM port của Basys 3 (mặc định tự dò FTDI)")
    ap.add_argument("--baud", type=int, default=2_000_000)
    ap.add_argument("--sim", action="store_true", help="Chạy giả lập không cần phần cứng Basys 3")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--http-port", type=int, default=8000)
    ap.add_argument("--mode", choices=["ptt", "vad"], default="ptt")
    ap.add_argument("--stt", choices=["auto", "google", "whisper"], default="auto")
    ap.add_argument("--translate", choices=["argos", "mymemory", "auto"], default="argos")
    ap.add_argument("--tts", choices=["auto", "pyttsx3", "google_tts", "fish_audio"], default="auto")
    ap.add_argument("--preload-whisper", action="store_true")
    args = ap.parse_args()

    settings = Settings(
        port=args.port,
        baud=args.baud,
        sim_mode=args.sim,
        http_host=args.host,
        http_port=args.http_port,
        mode=args.mode,
        stt_engine=args.stt,
        translate_engine=args.translate,
        tts_engine=args.tts,
        preload_whisper=args.preload_whisper,
    )
    app = create_app(settings)
    print(f"[VoiceBridge] Dashboard: http://{settings.http_host}:{settings.http_port}")
    uvicorn.run(app, host=settings.http_host, port=settings.http_port, log_level="info")


if __name__ == "__main__":
    main()
