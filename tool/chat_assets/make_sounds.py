"""Tạo hai tiếng của Nhắn tin bằng toán (sin + đường bao), không tệp bản quyền.

    python -I tool/chat_assets/make_sounds.py

- assets/chat/sounds/vut.wav  — "vút": quét tần số đi lên 0,14 s, khi máy chủ
  nhận tin mình gửi.
- assets/chat/sounds/ting.wav — "ting": hai hoạ âm tắt dần 0,26 s, khi có tin tới.
Mono 44,1 kHz 16-bit, đều ≤ 0,3 s, âm lượng vừa (đỉnh ~ -9 dBFS).
"""
import math
import pathlib
import struct
import wave

RATE = 44100
out = pathlib.Path(__file__).resolve().parents[2] / "assets" / "chat" / "sounds"
out.mkdir(parents=True, exist_ok=True)


def write(name: str, samples: list[float]) -> None:
    with wave.open(str(out / name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))
    print(name, f"{len(samples) / RATE:.3f}s")


def vut() -> list[float]:
    dur, f0, f1 = 0.14, 420.0, 1500.0
    n = int(dur * RATE)
    phase, s = 0.0, []
    for i in range(n):
        t = i / n
        f = f0 * (f1 / f0) ** t  # quét theo hàm mũ: nghe "vút" lên
        phase += 2 * math.pi * f / RATE
        env = math.sin(math.pi * t) ** 1.6  # lên rồi xuống, không tiếng tách
        s.append(0.33 * env * (math.sin(phase) + 0.18 * math.sin(2 * phase)))
    return s


def ting() -> list[float]:
    dur = 0.26
    n = int(dur * RATE)
    s = []
    for i in range(n):
        t = i / RATE
        attack = min(1.0, t / 0.004)
        tail = min(1.0, (dur - t) / 0.02)  # tắt hẳn ở cuối, không tách
        env = attack * tail * math.exp(-t * 14)
        v = math.sin(2 * math.pi * 1760 * t) + 0.45 * math.sin(2 * math.pi * 2637 * t) + 0.15 * math.sin(2 * math.pi * 3520 * t)
        s.append(0.22 * env * v)
    return s


write("vut.wav", vut())
write("ting.wav", ting())
