from __future__ import annotations

import asyncio
import os
from contextlib import asynccontextmanager
from dataclasses import asdict
from typing import Any, Dict, Set

from fastapi import FastAPI, HTTPException, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse, HTMLResponse
from pydantic import BaseModel

from .config import Settings
from .engine import VoiceBridgeEngine

STATIC_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "static")


class LcdRequest(BaseModel):
    line0: str = "VoiceBridge 2026"
    line1: str = "LCD Test OK"


class TextTestRequest(BaseModel):
    text: str
    direction: str | None = None


class ToneRequest(BaseModel):
    freq_hz: float = 440.0
    duration_s: float = 0.6


def create_app(settings: Settings) -> FastAPI:
    engine = VoiceBridgeEngine(settings)
    ws_clients: Set[WebSocket] = set()

    async def broadcast(payload: Dict[str, Any]) -> None:
        stale = []
        for ws in list(ws_clients):
            try:
                await ws.send_json(payload)
            except Exception:
                stale.append(ws)
        for ws in stale:
            ws_clients.discard(ws)

    def on_engine_event(payload: Dict[str, Any]) -> None:
        loop = engine._loop
        if loop and loop.is_running() and ws_clients:
            asyncio.run_coroutine_threadsafe(broadcast(payload), loop)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        engine.bind_event_loop(asyncio.get_running_loop())
        engine.add_listener(on_engine_event)
        engine.start()
        try:
            yield
        finally:
            engine.remove_listener(on_engine_event)
            engine.stop()

    app = FastAPI(title="VoiceBridge 2026", version="1.0.0", lifespan=lifespan)
    app.state.engine = engine

    @app.get("/", response_class=HTMLResponse)
    async def index():
        path = os.path.join(STATIC_DIR, "index.html")
        with open(path, "r", encoding="utf-8") as f:
            return HTMLResponse(f.read())

    @app.get("/api/state")
    async def get_state():
        return engine.get_snapshot()

    @app.post("/api/config")
    async def update_config(patch: Dict[str, Any]):
        updated = engine.update_config(patch)
        return {"updated": updated, "settings": settings.to_public_dict()}

    @app.post("/api/replay")
    async def replay():
        ok = engine.replay_last()
        return {"ok": ok}

    @app.post("/api/record/start")
    async def record_start():
        engine.start_manual_record()
        return {"ok": True, "recording": True}

    @app.post("/api/record/stop")
    async def record_stop():
        engine.stop_manual_record()
        return {"ok": True, "recording": False}

    @app.post("/api/test-lcd")
    async def test_lcd(req: LcdRequest):
        engine.test_lcd(req.line0, req.line1)
        l0, l1 = engine.lcd.current_lines
        return {"ok": True, "line0": l0, "line1": l1}

    @app.post("/api/test-tone")
    async def test_tone(req: ToneRequest):
        engine.test_tone_to_fpga(freq_hz=req.freq_hz, duration_s=req.duration_s)
        return {"ok": True}

    @app.post("/api/test-text")
    async def test_text(req: TextTestRequest):
        if not req.text.strip():
            raise HTTPException(status_code=400, detail="Text cannot be empty")
        entry = await asyncio.to_thread(engine.test_text_to_fpga, req.text.strip(), req.direction)
        return {"ok": True, "entry": entry}

    @app.get("/api/history")
    async def get_history():
        return {"items": [asdict(e) for e in list(engine.history)]}

    @app.get("/api/recordings/{filename}")
    async def get_recording(filename: str):
        if "/" in filename or "\\" in filename or ".." in filename:
            raise HTTPException(status_code=400, detail="Invalid filename")
        full = os.path.join(settings.recordings_dir, filename)
        if not os.path.isfile(full):
            raise HTTPException(status_code=404, detail="Recording not found")
        return FileResponse(full, media_type="audio/mpeg", filename=filename)

    @app.websocket("/ws")
    async def ws_endpoint(ws: WebSocket):
        await ws.accept()
        ws_clients.add(ws)
        try:
            await ws.send_json(engine.get_snapshot())
            while True:
                await ws.receive_text()
        except WebSocketDisconnect:
            pass
        finally:
            ws_clients.discard(ws)

    return app
