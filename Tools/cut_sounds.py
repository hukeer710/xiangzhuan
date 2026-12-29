#!/usr/bin/env python3
"""把 Tools/SoundSources 里的录音剪成 App 用的声音，写到 XiangZhuan/Sounds/*.m4a。

    python3 Tools/cut_sounds.py                 # App 里用的
    python3 Tools/cut_sounds.py --out 目录 名字... # 只剪几个，放到别处试听
"""
import subprocess, sys, tempfile, wave
from pathlib import Path

import numpy as np

RATE = 44100
HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "XiangZhuan" / "Sounds"


def read(name, start=0, end=None):
    src = next(p for p in (HERE / "SoundSources").glob(name + ".*") if p.suffix in (".mp3", ".wav", ".m4a"))
    with tempfile.TemporaryDirectory() as folder:
        wav = Path(folder) / "a.wav"
        subprocess.run(["afconvert", "-f", "WAVE", "-d", f"LEI16@{RATE}", "-c", "2", str(src), str(wav)], check=True)
        raw = wav.read_bytes()
    i = raw.index(b"data")
    size = int.from_bytes(raw[i + 4:i + 8], "little")
    body = raw[i + 8:i + 8 + size]
    x = np.frombuffer(body[:len(body) // 4 * 4], "<i2").reshape(-1, 2) / 32768
    return x[int(start * RATE):None if end is None else int(end * RATE)].copy()


def tone(x, low, high, slope=1.5):
    """去掉 low 以下的闷响，high 以上缓缓收掉。"""
    pad = 4096
    y = np.pad(x, ((pad, pad), (0, 0)), "reflect")
    f = np.maximum(np.fft.rfftfreq(len(y), 1 / RATE), 1)
    gain = 1 / np.sqrt((1 + (low / f) ** 6) * (1 + (f / high) ** (2 * slope)))
    return np.fft.irfft(np.fft.rfft(y, axis=0) * gain[:, None], len(y), axis=0)[pad:-pad]


def slow(x, k):
    """放慢，声音也跟着变低。"""
    t = np.arange(int(len(x) / k)) * k
    return np.stack([np.interp(t, np.arange(len(x)), x[:, c]) for c in (0, 1)], 1)


def even(x, amount=0.7, window=0.6):
    """把忽大忽小拉匀，大小由手来决定。"""
    w = np.hanning(int(RATE * window))
    n = len(w)
    e = np.sqrt(np.convolve(np.pad((x ** 2).mean(1), n, "reflect"), w / w.sum(), "same")[n:-n])
    return x * ((e.mean() / (e + 1e-6)) ** amount)[:, None]


def steady(x, window=61):
    """只留一直都在的底声：每个频率上突然冒出来的（爆裂、颗粒落地）都压回平时的响度。"""
    size, hop = 2048, 512
    w = np.hanning(size)
    out = np.zeros_like(x)
    starts = range(0, len(x) - size, hop)
    for c in (0, 1):
        spec = np.array([np.fft.rfft(x[i:i + size, c] * w) for i in starts])
        mag = np.abs(spec)
        padded = np.pad(mag, ((window // 2, window // 2), (0, 0)), "reflect")
        usual = np.median(np.lib.stride_tricks.sliding_window_view(padded, window, axis=0), axis=-1)
        spec *= np.minimum(1, usual * 1.5 / (mag + 1e-9))
        for k, i in enumerate(starts):
            out[i:i + size, c] += np.fft.irfft(spec[k], size) * w
    return out[size:-size]


def loop(x, seconds=0.5):
    """尾巴叠到开头上，循环起来听不出接缝。"""
    n = int(RATE * min(seconds, len(x) / RATE / 4))
    t = np.linspace(0, np.pi / 2, n)[:, None]
    y = x[n:].copy()
    y[-n:] = x[-n:] * np.cos(t) + x[:n] * np.sin(t)
    return y


def loud(x, db):
    """定好平均响度，再压住冒尖的。"""
    x = x * 10 ** (db / 20) / np.sqrt((x ** 2).mean())
    top = 10 ** (db / 20) * 8
    return np.tanh(x / top) * top


def heard(x):
    """耳朵听着有多响（A 计权）。低音多的和高音多的，这样比才公平。"""
    f = np.maximum(np.fft.rfftfreq(len(x), 1 / RATE), 1)
    gain = 12194 ** 2 * f ** 4 / ((f ** 2 + 20.6 ** 2) * np.sqrt((f ** 2 + 107.7 ** 2) * (f ** 2 + 737.9 ** 2)) * (f ** 2 + 12194 ** 2)) * 1.26
    y = np.fft.irfft(np.fft.rfft(x, axis=0) * gain[:, None], len(x), axis=0)
    return 20 * np.log10(np.sqrt((y ** 2).mean()) + 1e-12)


def background(x, db=-32):
    """背景声都定成一样响，换来换去不用再调音量。"""
    for _ in range(3):
        x = x * 10 ** ((db - heard(x)) / 20)
        top = np.sqrt((x ** 2).mean()) * 8
        x = np.tanh(x / top) * top
    return x


def sugar():
    """倒砂糖的录音里连续在倒的三段。"""
    return np.concatenate([read("98794", a, b) for a, b in ((7, 9), (11.6, 18.6), (26, 32))])


def noise(seconds):
    """白噪音：低的多、高的少，听着柔和。用傅里叶变换造出来的，本来就首尾相接。"""
    rng = np.random.default_rng(3)
    n = int(seconds * RATE)
    f = np.maximum(np.fft.rfftfreq(n, 1 / RATE), 20)
    gain = f ** -0.75 / np.sqrt(1 + (f / 7000) ** 2) / np.sqrt(1 + (60 / f) ** 4)
    x = np.stack([np.fft.irfft((rng.normal(size=len(f)) + 1j * rng.normal(size=len(f))) * gain, n) for _ in "LR"], 1)
    return x * 0.8 + x[:, ::-1] * 0.2


APP = {
    "burn": lambda: loop(read("burn-bed"), 2),
    "stir": lambda: loop(loud(even(tone(slow(read("624009", 4.4, 13.9), 0.72), 120, 3400), 0.5), -28)),
    "press": lambda: loop(loud(even(tone(slow(read("627070", 11.5, 18.3), 0.6), 80, 1500)), -26)),
    "feather": lambda: loop(loud(even(tone(read("627070", 27, 32.5), 700, 4200)), -35)),
    "pour": lambda: loop(loud(even(tone(steady(sugar(), 31), 700, 4200)), -37)),
    "scrape": lambda: loop(loud(even(tone(read("576088"), 300, 6500), 0.8, 0.8), -29)),
    "knock": lambda: read("knock"),
    # 香燃烧时的背景声，可以换。
    "rain": lambda: background(loop(tone(read("678435", 1, 74), 120, 8000), 3)),
    "stream": lambda: background(loop(tone(read("197023", 1, 74), 100, 8000), 3)),
    "bamboo": lambda: background(loop(even(tone(read("843520", 1, 119), 140, 10000), 0.55, 5), 4)),
    "crickets": lambda: background(loop(tone(read("333221", 1, 74), 260, 11000), 3)),
    "noise": lambda: background(noise(60)),
}


def save(name, x, folder):
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "a.wav"
        with wave.open(str(wav), "wb") as w:
            w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE)
            w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())
        folder.mkdir(parents=True, exist_ok=True)
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "128000", str(wav), str(folder / f"{name}.m4a")], check=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    folder = OUT
    if args[:1] == ["--out"]:
        folder, args = Path(args[1]), args[2:]
    for name in args or APP:
        x = APP[name]()
        save(name, x, folder)
        m = x.mean(1)
        print(f"{name}  {len(x) / RATE:.1f} 秒  平均 {20 * np.log10(m.std()):.0f} dB  冒尖 {np.abs(m).max() / m.std():.1f} 倍")
