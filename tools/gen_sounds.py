"""Makes the game's sound effects (sounds/*.wav) from scratch, with maths.

No recordings, so no licences to worry about. They're placeholders with
character: swap any file for a better one later (same name) and the game
uses it. Run from the project folder:

    python tools/gen_sounds.py

Needs numpy (pip install numpy).
"""
import os
import wave

import numpy as np

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "sounds")
rng = np.random.default_rng(7)


# --- Building blocks ------------------------------------------------------------

def t_of(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def env(t, attack=0.005, decay=0.2):
    """Fast attack, exponential decay."""
    a = np.clip(t / max(attack, 1e-6), 0, 1)
    return a * np.exp(-t / decay)


def sine_sweep(t, f0, f1, curve=1.0):
    """A sine whose pitch moves from f0 to f1 over the sound."""
    k = (t / t[-1]) ** curve
    freq = f0 + (f1 - f0) * k
    return np.sin(2 * np.pi * np.cumsum(freq) / RATE)


def noise(n):
    return rng.uniform(-1, 1, n)


def lowpass(x, cutoff):
    """One-pole low-pass. cutoff may be a number or an array (sweeps)."""
    cutoff = np.broadcast_to(cutoff, x.shape)
    out = np.empty_like(x)
    y = 0.0
    for i in range(len(x)):
        a = 1 - np.exp(-2 * np.pi * cutoff[i] / RATE)
        y += a * (x[i] - y)
        out[i] = y
    return out


def bandpass(x, low, high):
    return lowpass(x, high) - lowpass(x, low)


def metal(t, base, decay, ratios=(1.0, 2.32, 3.87, 5.41, 7.13)):
    """Inharmonic partials: a clank."""
    out = np.zeros_like(t)
    for i, r in enumerate(ratios):
        out += np.sin(2 * np.pi * base * r * t + i) * np.exp(-t / (decay / (1 + i * 0.6))) / (1 + i * 0.5)
    return out


def bell(t, freq, decay=0.6):
    return (np.sin(2 * np.pi * freq * t) + 0.4 * np.sin(2 * np.pi * freq * 2.76 * t)
            + 0.2 * np.sin(2 * np.pi * freq * 5.4 * t)) * env(t, 0.002, decay)


def place(dst, src, at):
    """Mix src into dst starting at `at` seconds."""
    i = int(at * RATE)
    n = min(len(src), len(dst) - i)
    dst[i:i + n] += src[:n]


def note(name):
    names = {"C": -9, "D": -7, "E": -5, "F": -4, "G": -2, "A": 0, "B": 2}
    return 440.0 * 2 ** ((names[name[0]] + 12 * (int(name[1]) - 4)) / 12)


def save(name, x, peak=0.9):
    x = np.asarray(x, dtype=np.float64)
    m = np.max(np.abs(x))
    if m > 0:
        x = x / m * peak
    # Tiny fade at the ends: no clicks.
    fade = min(64, len(x) // 4)
    x[:fade] *= np.linspace(0, 1, fade)
    x[-fade:] *= np.linspace(1, 0, fade)
    data = (x * 32767).astype("<i2").tobytes()
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(data)
    print("  %-14s %.2f s" % (name, len(x) / RATE))


def save_loop(name, x, crossfade=0.15):
    """Saves a sound that loops without a seam: its end fades into its start."""
    n = int(crossfade * RATE)
    head, body, tail = x[:n], x[n:-n], x[-n:]
    ramp = np.linspace(0, 1, n)
    joined = np.concatenate([body, tail * (1 - ramp) + head * ramp])
    m = np.max(np.abs(joined))
    joined = joined / m * 0.9
    data = (joined * 32767).astype("<i2").tobytes()
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(data)
    print("  %-14s %.2f s (loop)" % (name, len(joined) / RATE))


# --- The sounds -------------------------------------------------------------------

def clunk():  # A part bolted on.
    t = t_of(0.3)
    x = np.sin(2 * np.pi * 95 * t) * env(t, 0.002, 0.06) * 1.2
    x += metal(t, 410, 0.09) * 0.5
    x += lowpass(noise(len(t)), 3000) * env(t, 0.001, 0.015) * 1.5
    return x


def pop():  # A part taken off.
    t = t_of(0.16)
    return sine_sweep(t, 260, 760, 0.6) * env(t, 0.002, 0.05) + \
        lowpass(noise(len(t)), 4000) * env(t, 0.001, 0.01)


def crash(size):  # The vehicle hit something.
    t = t_of(0.5 + 0.6 * size)
    x = lowpass(noise(len(t)), 1500 + 2500 * size) * env(t, 0.002, 0.08 + 0.12 * size) * 1.5
    x += metal(t, 300 - 80 * size, 0.2 + 0.25 * size) * 0.8
    x += np.sin(2 * np.pi * (70 - 15 * size) * t) * env(t, 0.003, 0.12 + 0.1 * size) * 1.4
    for _ in range(int(3 + 8 * size)):  # Bits clattering about.
        click_t = t_of(0.05)
        place(x, metal(click_t, rng.uniform(900, 2400), 0.02) * rng.uniform(0.2, 0.5),
              rng.uniform(0.05, 0.25 + 0.45 * size))
    return x


def thud():  # A heavy landing.
    t = t_of(0.35)
    return sine_sweep(t, 95, 45) * env(t, 0.003, 0.09) * 1.3 + \
        lowpass(noise(len(t)), 500) * env(t, 0.002, 0.05)


def crunch():  # A part broke off.
    t = t_of(0.45)
    x = np.zeros_like(t)
    for _ in range(14):
        g = t_of(rng.uniform(0.02, 0.06))
        place(x, bandpass(noise(len(g)), 400, 3500) * env(g, 0.001, 0.015), rng.uniform(0, 0.3))
    x += metal(t, 520, 0.12) * 0.4
    return x


def splash():
    t = t_of(1.0)
    cut = 6000 * np.exp(-t / 0.25) + 300
    x = lowpass(noise(len(t)), cut) * env(t, 0.01, 0.35)
    for _ in range(9):  # Bubbles.
        b = t_of(0.06)
        place(x, sine_sweep(b, rng.uniform(500, 900), rng.uniform(1100, 1700)) * env(b, 0.002, 0.02) * 0.4,
              rng.uniform(0.15, 0.8))
    return x


def chime():  # Checkpoint.
    t = t_of(1.1)
    x = np.zeros_like(t)
    for i, n in enumerate(["C5", "E5", "G5", "C6"]):
        place(x, bell(t_of(0.8), note(n), 0.35), i * 0.09)
    return x


def fanfare():  # Finish line.
    t = t_of(2.0)
    x = np.zeros_like(t)

    def horn(seconds, freq):
        h = t_of(seconds)
        vib = 1 + 0.006 * np.sin(2 * np.pi * 5.5 * h) * np.clip(h / 0.2, 0, 1)
        phase = 2 * np.pi * np.cumsum(freq * vib) / RATE
        tone = sum(np.sin(k * phase) / k ** 1.3 for k in range(1, 9))
        amp = np.clip(h / 0.02, 0, 1) * np.clip((seconds - h) / 0.06, 0, 1)
        return tone * amp

    for at, n, length in [(0, "G4", 0.14), (0.16, "C5", 0.14), (0.32, "E5", 0.14), (0.48, "G5", 0.9)]:
        place(x, horn(length, note(n)), at)
    place(x, horn(0.9, note("E5")) * 0.6, 0.48)
    place(x, horn(0.9, note("C5")) * 0.5, 0.48)
    return lowpass(x, 5000)


def cash():  # Bought a part.
    t = t_of(0.9)
    x = np.zeros_like(t)
    place(x, bell(t_of(0.6), 1320, 0.25), 0.0)
    place(x, bell(t_of(0.7), 1760, 0.3), 0.08)
    for _ in range(7):  # Coins.
        c = t_of(0.08)
        place(x, metal(c, rng.uniform(2500, 4200), 0.03) * 0.35, rng.uniform(0.12, 0.5))
    return x


def whoosh():  # Lasso thrown.
    t = t_of(0.45)
    k = t / t[-1]
    cut = 400 + 2800 * np.sin(np.pi * k)
    return lowpass(noise(len(t)), cut) * np.sin(np.pi * k) ** 1.5


def snap():  # Rope tied or lasso caught.
    t = t_of(0.14)
    return lowpass(noise(len(t)), 5000) * env(t, 0.001, 0.008) * 1.3 + \
        sine_sweep(t, 700, 180) * env(t, 0.002, 0.04)


def twang():  # Rope snapped.
    period = int(RATE / 110)
    n = int(0.9 * RATE)
    buf = noise(period)
    out = np.empty(n)
    for i in range(n):  # Karplus-Strong plucked string.
        out[i] = buf[i % period]
        buf[i % period] = 0.497 * (buf[i % period] + buf[(i + 1) % period])
    t = t_of(0.9)
    return out * env(t, 0.001, 0.35) + np.pad(snap(), (0, n - len(snap())))


def clank():  # Trailer hitched.
    t = t_of(0.5)
    return metal(t, 240, 0.25) + lowpass(noise(len(t)), 2500) * env(t, 0.001, 0.01)


def tick():  # One click of a ratchet (winch, wrench).
    t = t_of(0.05)
    return metal(t, 1800, 0.008) + lowpass(noise(len(t)), 6000) * env(t, 0.0005, 0.004)


def boing():  # Jump, grabber.
    t = t_of(0.35)
    wobble = 1 + 0.12 * np.sin(2 * np.pi * 18 * t) * np.exp(-t / 0.15)
    freq = (180 + 380 * (1 - np.exp(-t / 0.05))) * wobble
    return np.sin(2 * np.pi * np.cumsum(freq) / RATE) * env(t, 0.003, 0.12)


def bloop(up=True):  # Loot picked up / put down.
    t = t_of(0.14)
    return sine_sweep(t, 420, 980) * env(t, 0.003, 0.05) if up else \
        sine_sweep(t, 700, 260) * env(t, 0.003, 0.06)


def squish():  # Sat down.
    t = t_of(0.28)
    return sine_sweep(t, 170, 80) * env(t, 0.01, 0.08) + \
        lowpass(noise(len(t)), 900) * env(t, 0.01, 0.06) * 0.8


def step():  # A footstep.
    t = t_of(0.07)
    return lowpass(noise(len(t)), 900) * env(t, 0.001, 0.015) + \
        np.sin(2 * np.pi * 110 * t) * env(t, 0.001, 0.02) * 0.5


def click():  # A menu button.
    t = t_of(0.04)
    return np.sin(2 * np.pi * 1900 * t) * env(t, 0.0005, 0.008)


def whoop():  # Regroup, respawn.
    t = t_of(0.5)
    return sine_sweep(t, 300, 1500, 2.0) * np.sin(np.pi * t / t[-1]) * 0.8 + \
        sine_sweep(t, 450, 2250, 2.0) * np.sin(np.pi * t / t[-1]) * 0.3


def vroom():  # Engine starting.
    t = t_of(0.8)
    k = t / t[-1]
    freq = 30 + 50 * np.sin(np.pi * np.clip(k * 1.3, 0, 1)) ** 2
    phase = 2 * np.pi * np.cumsum(freq) / RATE
    tone = sum(np.sin(h * phase) / h for h in range(1, 10))
    sputter = 0.6 + 0.4 * np.sign(np.sin(phase * 0.5))
    return lowpass(tone * sputter, 1800) * env(t, 0.03, 0.4)


def engine_loop():  # Idling engine; the game changes its pitch with speed.
    t = t_of(2.0)
    base = 55.0  # Whole cycles in the sound, so it loops cleanly.
    tone = sum(np.sin(2 * np.pi * base * h * t + h) / h ** 0.9 for h in range(1, 14))
    putt = 0.65 + 0.35 * np.sin(2 * np.pi * base / 2 * t) ** 8  # Cylinders firing.
    rough = lowpass(noise(len(t)), 700) * 0.4
    return lowpass(tone * putt + rough, 2200)


def booster_loop():  # Boosters roaring.
    t = t_of(2.0)
    roar = bandpass(noise(len(t)), 120, 2600)
    crackle = (rng.uniform(0, 1, len(t)) > 0.9985) * rng.uniform(-1, 1, len(t)) * 3
    return roar + lowpass(crackle, 3000)


SOUNDS = {
    "clunk": clunk, "pop": pop,
    "crash_small": lambda: crash(0.0), "crash_big": lambda: crash(1.0),
    "thud": thud, "crunch": crunch, "splash": splash,
    "chime": chime, "fanfare": fanfare, "cash": cash,
    "whoosh": whoosh, "snap": snap, "twang": twang, "clank": clank, "tick": tick,
    "boing": boing, "bloop_up": lambda: bloop(True), "bloop_down": lambda: bloop(False),
    "squish": squish, "step": step, "click": click, "whoop": whoop, "vroom": vroom,
}
LOOPS = {"engine_loop": engine_loop, "booster_loop": booster_loop}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    print("Writing to", OUT)
    for name, make in SOUNDS.items():
        save(name, make())
    for name, make in LOOPS.items():
        # The engine: a whole number of firing cycles (27.5 Hz) between the
        # loop points, so its seam doesn't smear.
        save_loop(name, make(), 2.0 - 50 / 27.5 if name == "engine_loop" else 0.15)
