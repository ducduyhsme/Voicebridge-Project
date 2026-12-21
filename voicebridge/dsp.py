from __future__ import annotations

import io
import math
import unicodedata
import wave
from typing import Dict, Optional, Tuple, Union

import av
import lameenc
import numpy as np

FS_FPGA = 100_000_000 / 2048.0   # 48828.125 Hz
FS_FPGA_INT = round(FS_FPGA)     # 48828 Hz
FS_STT = 16_000


def samples21_to_float32(samples_i32: np.ndarray) -> np.ndarray:
    """Convert signed 21-bit FPGA samples to DC-removed float32 in [-1, 1]."""
    arr = np.asarray(samples_i32, dtype=np.float32)
    if arr.size == 0:
        return arr
    x = arr / float(1 << 20)
    x -= float(np.mean(x))
    return x


def float32_to_pcm16(x: np.ndarray, normalize: bool = False, target_peak: float = 0.89) -> np.ndarray:
    if x.size == 0:
        return np.zeros(0, dtype=np.int16)
    y = np.asarray(x, dtype=np.float32)
    if normalize:
        peak = float(np.max(np.abs(y)))
        if peak > 1e-4:
            gain = min(target_peak / peak, 16.0)
            y = y * gain
    y = np.clip(y, -1.0, 1.0)
    return (y * 32767.0).astype(np.int16)


def bandpass_voice_fft(
    x: np.ndarray,
    fs: float,
    low_hz: float = 85.0,
    high_hz: float = 7200.0,
    roll_hz: float = 55.0,
) -> np.ndarray:
    """Zero-phase FFT bandpass filter with raised-cosine transitions (pure NumPy)."""
    n = len(x)
    if n < 64:
        return x.astype(np.float32, copy=True)

    spec = np.fft.rfft(x.astype(np.float32))
    freqs = np.fft.rfftfreq(n, d=1.0 / fs)
    mask = np.ones_like(freqs, dtype=np.float32)

    lo_stop = max(0.0, low_hz - roll_hz)
    mask[freqs <= lo_stop] = 0.0
    lo_band = (freqs > lo_stop) & (freqs < low_hz)
    if np.any(lo_band):
        t = (freqs[lo_band] - lo_stop) / max(low_hz - lo_stop, 1e-6)
        mask[lo_band] = 0.5 * (1.0 - np.cos(np.pi * t))

    hi_stop = min(fs * 0.5, high_hz + roll_hz * 8.0)
    mask[freqs >= hi_stop] = 0.0
    hi_band = (freqs > high_hz) & (freqs < hi_stop)
    if np.any(hi_band):
        t = (freqs[hi_band] - high_hz) / max(hi_stop - high_hz, 1e-6)
        mask[hi_band] = 0.5 * (1.0 + np.cos(np.pi * t))

    return np.fft.irfft(spec * mask, n=n).astype(np.float32)


def estimate_noise_spectrum(noise_f32: np.ndarray, n_fft: int = 512, hop: int = 256) -> Optional[np.ndarray]:
    """Estimate average magnitude spectrum from ambient silence buffer."""
    x = np.asarray(noise_f32, dtype=np.float32)
    if x.size < n_fft:
        return None
    win = np.hanning(n_fft).astype(np.float32)
    n_frames = 1 + (x.size - n_fft) // hop
    if n_frames <= 0:
        return None
    mags = np.zeros(n_fft // 2 + 1, dtype=np.float32)
    for idx in range(n_frames):
        seg = x[idx * hop : idx * hop + n_fft] * win
        mags += np.abs(np.fft.rfft(seg))
    return mags / float(n_frames)


def spectral_noise_reduce(
    x: np.ndarray,
    noise_mag: Optional[np.ndarray],
    n_fft: int = 512,
    hop: int = 256,
    oversub: float = 1.35,
    floor: float = 0.08,
) -> np.ndarray:
    """50%-overlap Hann STFT spectral subtraction with spectral floor (pure NumPy)."""
    if noise_mag is None or x.size < n_fft:
        return x.astype(np.float32, copy=True)

    win = np.hanning(n_fft).astype(np.float32)
    pad = n_fft
    xp = np.pad(x.astype(np.float32), (pad, pad))
    n_frames = 1 + (xp.size - n_fft) // hop
    out = np.zeros_like(xp, dtype=np.float32)
    wsum = np.zeros_like(xp, dtype=np.float32)
    win_sq = win * win

    for idx in range(n_frames):
        start = idx * hop
        frame = xp[start : start + n_fft] * win
        spec = np.fft.rfft(frame)
        mag = np.abs(spec)
        clean_mag = np.maximum(mag - oversub * noise_mag, floor * mag)
        gain = clean_mag / np.maximum(mag, 1e-8)
        y_frame = np.fft.irfft(spec * gain, n=n_fft).astype(np.float32) * win
        out[start : start + n_fft] += y_frame
        wsum[start : start + n_fft] += win_sq

    valid = wsum > 1e-6
    out[valid] /= wsum[valid]
    return out[pad : pad + x.size].astype(np.float32)


def resample_pcm16(pcm16: np.ndarray, src_rate: int, dst_rate: int) -> np.ndarray:
    """High-quality resampling using PyAV AudioResampler with tail flush."""
    arr = np.ascontiguousarray(pcm16, dtype=np.int16)
    if arr.size == 0 or int(src_rate) == int(dst_rate):
        return arr

    resampler = av.AudioResampler(format="s16", layout="mono", rate=int(dst_rate))
    frame = av.AudioFrame(format="s16", layout="mono", samples=arr.size)
    frame.sample_rate = int(src_rate)
    frame.planes[0].update(arr.tobytes())

    chunks = []
    for out_frame in resampler.resample(frame):
        chunks.append(out_frame.to_ndarray().reshape(-1))
    for out_frame in resampler.resample(None):
        chunks.append(out_frame.to_ndarray().reshape(-1))

    if not chunks:
        return np.zeros(0, dtype=np.int16)
    return np.concatenate(chunks).astype(np.int16, copy=False)


def pcm16_to_wav_bytes(pcm16: np.ndarray, sample_rate: int) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(int(sample_rate))
        w.writeframes(np.asarray(pcm16, dtype=np.int16).tobytes())
    return buf.getvalue()


def pcm16_to_mp3_bytes(pcm16: np.ndarray, sample_rate: int, bitrate: int = 64) -> bytes:
    enc = lameenc.Encoder()
    enc.set_bit_rate(int(bitrate))
    enc.set_in_sample_rate(int(sample_rate))
    enc.set_channels(1)
    enc.set_quality(2)
    return enc.encode(np.asarray(pcm16, dtype=np.int16).tobytes()) + enc.flush()


def decode_audio_to_fpga_pcm16(source: Union[str, bytes]) -> np.ndarray:
    """Decode WAV/MP3/FLAC file path or bytes into mono int16 @ 48828 Hz."""
    if isinstance(source, (bytes, bytearray)):
        container = av.open(io.BytesIO(bytes(source)))
    else:
        container = av.open(source)

    resampler = av.AudioResampler(format="s16", layout="mono", rate=FS_FPGA_INT)
    chunks = []
    with container:
        for frame in container.decode(audio=0):
            for out_frame in resampler.resample(frame):
                chunks.append(out_frame.to_ndarray().reshape(-1))
        for out_frame in resampler.resample(None):
            chunks.append(out_frame.to_ndarray().reshape(-1))

    if not chunks:
        return np.zeros(0, dtype=np.int16)
    return np.concatenate(chunks).astype(np.int16, copy=False)


def _estimate_snr_db(x: np.ndarray) -> float:
    if x.size < 256:
        return 0.0
    frame_len = 256
    n_f = x.size // frame_len
    frames = x[: n_f * frame_len].reshape(n_f, frame_len)
    rms = np.sqrt(np.mean(frames * frames, axis=1) + 1e-12)
    p15 = float(np.percentile(rms, 15))
    p90 = float(np.percentile(rms, 90))
    return round(20.0 * math.log10(max(p90, 1e-6) / max(p15, 1e-6)), 1)


def preprocess_for_stt(
    samples_i32: np.ndarray,
    noise_samples_i32: Optional[np.ndarray] = None,
    noise_filter_enabled: bool = True,
) -> Tuple[np.ndarray, bytes, Dict[str, float]]:
    """Full DSP chain: 21-bit -> float32 -> 16 kHz -> bandpass -> spectral NR -> WAV."""
    x_48 = samples21_to_float32(samples_i32)
    if x_48.size == 0:
        empty = np.zeros(0, dtype=np.int16)
        return empty, pcm16_to_wav_bytes(empty, FS_STT), {"duration_s": 0.0, "snr_before_db": 0.0, "snr_after_db": 0.0}

    snr_before = _estimate_snr_db(x_48)
    pcm_16_raw = resample_pcm16(float32_to_pcm16(x_48, normalize=False), FS_FPGA_INT, FS_STT)
    x = pcm_16_raw.astype(np.float32) / 32767.0

    if noise_filter_enabled:
        x = bandpass_voice_fft(x, FS_STT, low_hz=85.0, high_hz=7200.0)
        noise_mag = None
        if noise_samples_i32 is not None and len(noise_samples_i32) >= 2048:
            n_48 = samples21_to_float32(noise_samples_i32)
            n_16 = resample_pcm16(float32_to_pcm16(n_48, normalize=False), FS_FPGA_INT, FS_STT)
            nf = bandpass_voice_fft(n_16.astype(np.float32) / 32767.0, FS_STT, low_hz=85.0, high_hz=7200.0)
            noise_mag = estimate_noise_spectrum(nf)
        if noise_mag is None and x.size >= 3200:
            n_f = x.size // 512
            if n_f >= 4:
                frames = x[: n_f * 512].reshape(n_f, 512)
                rms = np.sqrt(np.mean(frames * frames, axis=1) + 1e-12)
                quiet_idx = np.argsort(rms)[: max(2, n_f // 6)]
                noise_mag = estimate_noise_spectrum(frames[quiet_idx].reshape(-1))
        x = spectral_noise_reduce(x, noise_mag, oversub=1.35, floor=0.08)

    snr_after = _estimate_snr_db(x)
    pcm16_out = float32_to_pcm16(x, normalize=True, target_peak=0.89)
    wav_bytes = pcm16_to_wav_bytes(pcm16_out, FS_STT)
    metrics = {
        "duration_s": round(pcm16_out.size / float(FS_STT), 2),
        "snr_before_db": snr_before,
        "snr_after_db": snr_after,
        "rms_db": round(20.0 * math.log10(max(float(np.sqrt(np.mean(x * x) + 1e-12)), 1e-6)), 1),
    }
    return pcm16_out, wav_bytes, metrics


def to_lcd_ascii(text: str) -> str:
    """Strip Vietnamese diacritics and filter to HD44780/UART-safe ASCII 0x20..0x7D."""
    if not text:
        return ""
    s = text.replace("Đ", "D").replace("đ", "d").replace("~", "-")
    s = unicodedata.normalize("NFD", s)
    out = []
    for ch in s:
        if unicodedata.combining(ch):
            continue
        code = ord(ch)
        if 0x20 <= code <= 0x7D:
            out.append(ch)
        elif ch in ("\n", "\r", "\t"):
            out.append(" ")
    return " ".join("".join(out).split())
