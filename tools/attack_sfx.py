"""Sound effects for the attack animations (AttackFx): one firing sound per
style and one impact per style that has its own hit animation, synthesized
(layered noise, swept tones, filters, saturation, a short slap echo), timed
to the animations in scripts/ui/AttackFx.gd.

    python tools/attack_sfx.py <out dir>

Writes 44.1 kHz 16-bit mono WAVs named <fire|hit>_<style>.wav, and
together/ (each firing sound with its hit, as the animation times them). Each sound is
seeded, so a rerun gives the same files. Needs numpy only.
"""
import math
import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100


# ---------- building blocks ----------

def t_axis(seconds):
    return np.arange(int(seconds * SR)) / SR


def rng(seed):
    return np.random.default_rng(seed)


def noise(seconds, seed):
    return rng(seed).uniform(-1.0, 1.0, int(seconds * SR))


def env(t, attack=0.002, decay=10.0, start=0.0):
    """Linear attack, exponential decay, silent before `start`."""
    u = t - start
    a = np.clip(u / max(attack, 1e-5), 0.0, 1.0)
    return np.where(u < 0, 0.0, a * np.exp(-decay * np.maximum(u, 0.0)))


def adsr(t, a, s_end, r, start=0.0):
    """Attack `a`, hold until `s_end`, release over `r` (seconds)."""
    u = t - start
    up = np.clip(u / a, 0.0, 1.0)
    down = np.clip(1.0 - (u - s_end) / r, 0.0, 1.0)
    return np.where(u < 0, 0.0, up * down)


def sweep(t, f0, f1, k=None, start=0.0):
    """A sine sweeping f0 -> f1 (exponentially at rate k, else over the clip)."""
    u = np.maximum(t - start, 0.0)
    if k is None:
        k = 1.0 / max(t[-1] - start, 1e-3)
        f = f0 * (f1 / f0) ** np.clip(u * k, 0, 1)
    else:
        f = f1 + (f0 - f1) * np.exp(-k * u)
    phase = 2 * np.pi * np.cumsum(f) / SR
    return np.where(t < start, 0.0, np.sin(phase))


def biquad(x, kind, freq, q=0.707):
    """RBJ biquad; `freq` a number or an array (cutoff moving per sample,
    updated every 32 samples)."""
    n = len(x)
    freq = np.broadcast_to(np.asarray(freq, dtype=float), (n,))
    y = np.zeros(n)
    x1 = x2 = y1 = y2 = 0.0
    b0 = b1 = b2 = a1 = a2 = 0.0
    for i in range(n):
        if i % 32 == 0:
            f = min(max(freq[i], 20.0), SR * 0.45)
            w = 2 * math.pi * f / SR
            cw, sw = math.cos(w), math.sin(w)
            alpha = sw / (2 * q)
            if kind == "lp":
                b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
            elif kind == "hp":
                b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
            else:  # band-pass, 0 dB peak
                b0, b1, b2 = alpha, 0.0, -alpha
            a0 = 1 + alpha
            a1, a2 = -2 * cw / a0, (1 - alpha) / a0
            b0, b1, b2 = b0 / a0, b1 / a0, b2 / a0
        xi = x[i]
        yi = b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, xi, y1, yi
        y[i] = yi
    return y


def lp(x, f, q=0.707):
    return biquad(x, "lp", f, q)


def hp(x, f, q=0.707):
    return biquad(x, "hp", f, q)


def bp(x, f, q=2.0):
    return biquad(x, "bp", f, q)


def drive(x, amount):
    return np.tanh(x * amount) / np.tanh(amount)


def ring(t, freqs, decays, amps, start=0.0):
    """Inharmonic metal: decaying partials."""
    out = np.zeros_like(t)
    for f, d, a in zip(freqs, decays, amps):
        out += a * np.sin(2 * np.pi * f * np.maximum(t - start, 0)) * env(t, 0.001, d, start)
    return out


def crackle(t, density, seed, start=0.0, stop=None, width=0.0015):
    """Sparse random clicks (fire, debris, sparks)."""
    r = rng(seed)
    out = np.zeros_like(t)
    stop = t[-1] if stop is None else stop
    count = int(density * (stop - start))
    for _ in range(count):
        at = r.uniform(start, stop)
        i = int(at * SR)
        n = int(width * SR) + 1
        if i + n < len(out):
            out[i:i + n] += r.uniform(0.3, 1.0) * r.choice([-1, 1]) * np.exp(-np.arange(n) / (n / 4))
    return out


def echo(x, delays=((0.085, 0.28), (0.15, 0.16), (0.23, 0.08)), lowpass=2500):
    """A short outdoor slap (the shot coming back off the battlefield)."""
    wet = np.zeros_like(x)
    for d, g in delays:
        k = int(d * SR)
        wet[k:] += x[:-k] * g
    return x + lp(wet, lowpass)


def pad_to(x, seconds):
    n = int(seconds * SR)
    return np.pad(x, (0, max(0, n - len(x))))[:n]


def finish(x, peak_db=-1.0, fade=0.03):
    x = x - np.mean(x)
    n = int(fade * SR)
    if n and len(x) > n:
        x[-n:] *= np.linspace(1, 0, n)
    p = np.max(np.abs(x)) or 1.0
    x = x / p * 10 ** (peak_db / 20)
    # held sounds (beams, sprays) would sound far louder than a shot at the
    # same peak: no sound's loudness goes over MAX_RMS_DB
    rms = math.sqrt(float(np.mean(x ** 2)))
    cap = 10 ** (MAX_RMS_DB / 20)
    return x * (cap / rms) if rms > cap else x


MAX_RMS_DB = -13.0


# ---------- the sounds ----------

def fire_shot():
    """Heavy round (muzzle_heavy + round_heavy): a cannon's boom and crack."""
    t = t_axis(1.1)
    crack = hp(noise(1.1, 1), 2500) * env(t, 0.0005, 70)
    body = lp(noise(1.1, 2), 2200 * np.exp(-6 * t) + 180) * env(t, 0.002, 9)
    boom = sweep(t, 140, 42, k=18) * env(t, 0.002, 7)
    snap = bp(noise(1.1, 3), 1400, 3) * env(t, 0.001, 30)
    x = 0.7 * crack + 0.9 * body + 1.1 * boom + 0.5 * snap
    return echo(drive(x, 2.2))


def fire_burst():
    """Light round (muzzle_small): a short, sharp gun report (one per hit)."""
    t = t_axis(0.4)
    crack = hp(noise(0.4, 11), 3000) * env(t, 0.0004, 90)
    body = lp(noise(0.4, 12), 3500 * np.exp(-14 * t) + 300) * env(t, 0.001, 26)
    thump = sweep(t, 220, 90, k=40) * env(t, 0.001, 30)
    ping = ring(t, [2650, 4100], [45, 60], [0.15, 0.08])
    x = 0.8 * crack + 0.8 * body + 0.7 * thump + ping
    return echo(drive(x, 2.0), delays=((0.06, 0.18), (0.11, 0.08)))


def fire_missile():
    """A missile launch: ignition pop, then the motor's roar leaving."""
    d = 1.3
    t = t_axis(d)
    pop = lp(noise(d, 21), 1800) * env(t, 0.001, 40) + sweep(t, 160, 60, k=30) * env(t, 0.001, 22)
    motor_env = adsr(t, 0.05, 0.25, 0.9)
    hiss = bp(noise(d, 22), 900 + 1700 * np.clip(t / 0.35, 0, 1), 1.2) * motor_env
    roar = lp(noise(d, 23), 260) * motor_env * 2.0
    flutter = 1.0 + 0.25 * np.sin(2 * np.pi * 38 * t)
    x = 0.8 * pop + (0.9 * hiss + 0.8 * roar) * flutter * np.exp(-1.2 * t)
    return drive(x, 1.6)


def fire_swarm():
    """Three small rockets out in quick succession (0, 0.07, 0.14 s)."""
    d = 1.1
    t = t_axis(d)
    x = np.zeros_like(t)
    for n, (at, f) in enumerate([(0.0, 1.0), (0.07, 1.18), (0.14, 0.9)]):
        pop = hp(noise(d, 31 + n), 1200) * env(t, 0.0008, 70, at)
        e = adsr(t, 0.03, 0.12, 0.5, at)
        hiss = bp(noise(d, 41 + n), (1500 + 2000 * np.clip((t - at) / 0.25, 0, 1)) * f, 1.5) * e
        x += 0.6 * pop + 0.75 * hiss * np.exp(-2.5 * np.maximum(t - at, 0))
    return drive(x, 1.4)


def fire_mortar():
    """A mortar: the tube's hollow thoomp, then the shell whistling down
    (it drops from 0.25 s and lands at 0.55 s)."""
    d = 0.9
    t = t_axis(d)
    thoomp = sweep(t, 95, 48, k=14) * env(t, 0.003, 11)
    tube = bp(noise(d, 51), 420, 4) * env(t, 0.002, 18)
    puff = lp(noise(d, 52), 900) * env(t, 0.002, 16)
    whistle = sweep(t, 2600, 900, start=0.22) * adsr(t, 0.06, 0.24, 0.08, 0.22)
    x = 1.1 * thoomp + 0.6 * tube + 0.5 * puff + 0.16 * whistle
    return echo(drive(x, 1.8))


def _spray_env(t):
    return adsr(t, 0.05, 0.55, 0.3)


def fire_spray_fire():
    """Flamethrower: a roaring, crackling jet."""
    d = 1.0
    t = t_axis(d)
    e = _spray_env(t)
    roar = lp(noise(d, 61), 700 + 500 * np.sin(2 * np.pi * 3 * t) ** 2, 0.9) * 2.2
    whoosh = bp(noise(d, 62), 1800, 0.8)
    rumble = 1.0 + 0.35 * lp(noise(d, 63), 12) * 30
    pops = crackle(t, 140, 64, 0.03, 0.8)
    x = (roar * rumble + 0.5 * whoosh) * e + 0.5 * pops
    return drive(x, 1.8)


def fire_spray_acid():
    """Acid spray: a wet hiss with bubbling and sizzle."""
    d = 1.0
    t = t_axis(d)
    e = _spray_env(t)
    hiss = hp(noise(d, 71), 2800) * 0.8
    wet = bp(noise(d, 72), 1100 + 500 * np.sin(2 * np.pi * 9 * t), 3) * 1.5
    r = rng(73)
    bubbles = np.zeros_like(t)
    for _ in range(26):
        at = r.uniform(0.04, 0.8)
        bubbles += sweep(t, r.uniform(500, 900), r.uniform(1400, 2200), k=60, start=at) * env(t, 0.002, 70, at) * 0.35
    sizzle = crackle(t, 400, 74, 0.05, 0.85, width=0.0006)
    x = (hiss + wet) * e + bubbles + 0.35 * hp(sizzle, 3000)
    return drive(x, 1.4)


def fire_spray_frost():
    """Cryo jet: a cold pressurized hiss with a high whistle and ice tinkles."""
    d = 1.0
    t = t_axis(d)
    e = _spray_env(t)
    jet = hp(noise(d, 81), 1800) * 0.9
    whistle = bp(noise(d, 82), 5200, 14) * 2.5
    r = rng(83)
    tinkle = np.zeros_like(t)
    for _ in range(18):
        at = r.uniform(0.08, 0.85)
        f = r.uniform(3200, 7000)
        tinkle += ring(t, [f, f * 1.51], [55, 70], [0.12, 0.06], at)
    x = (jet + whistle) * e + tinkle
    return drive(x, 1.3)


def fire_spray_steam():
    """Steam jet: a hard pressure-release blast, chuffing as it goes."""
    d = 1.0
    t = t_axis(d)
    e = adsr(t, 0.015, 0.5, 0.35)
    blast = bp(noise(d, 91), 2600 - 900 * np.clip(t / 0.8, 0, 1), 0.7) * 1.4
    chuff = 1.0 + 0.3 * np.sin(2 * np.pi * 7 * t)
    low = lp(noise(d, 92), 300) * env(t, 0.004, 9) * 2.0
    x = blast * e * chuff + low
    return drive(x, 1.5)


def fire_slash():
    """A blade swing (it connects at 0.12 s): a fast whoosh."""
    d = 0.35
    t = t_axis(d)
    bell = np.exp(-((t - 0.09) / 0.045) ** 2)
    whoosh = bp(noise(d, 101), 500 + 3200 * bell, 2.2) * bell
    edge = hp(noise(d, 102), 5000) * bell * 0.25
    return drive(1.4 * whoosh + edge, 1.2)


def fire_smash():
    """A heavy arm coming down (it connects at 0.06 s): hydraulics and a low swoosh."""
    d = 0.3
    t = t_axis(d)
    bell = np.exp(-((t - 0.04) / 0.035) ** 2)
    swoosh = bp(noise(d, 111), 250 + 700 * bell, 1.5) * bell * 1.6
    hyd = hp(noise(d, 112), 3500) * adsr(t, 0.005, 0.05, 0.05) * 0.35
    servo = sweep(t, 180, 320, k=25) * adsr(t, 0.005, 0.05, 0.04) * 0.25
    return drive(swoosh + hyd + servo, 1.3)


def _beam_env(t):
    return adsr(t, 0.02, 0.32, 0.12)  # AttackFx.BEAM_SECONDS


def fire_beam_electric():
    """Electric arc: a crackling, buzzing zap."""
    d = 0.6
    t = t_axis(d)
    e = _beam_env(t)
    saw = 2 * ((60 * t) % 1.0) - 1
    buzz = lp(saw + 0.5 * (2 * ((120.5 * t) % 1.0) - 1), 1800) * 0.6
    r = rng(121)
    gate = np.repeat(r.uniform(0, 1, int(d * 400) + 1) > 0.45, SR // 400 + 1)[:len(t)]
    arcs = bp(noise(d, 122), 3500, 0.8) * gate * 1.4
    onset = sweep(t, 4000, 300, k=40) * env(t, 0.001, 25) * 0.6
    snaps = hp(crackle(t, 250, 123, 0.0, 0.4, 0.0008), 2000)
    x = (buzz + arcs) * e + onset + 0.6 * snaps
    return drive(x, 1.6)


def fire_beam_laser():
    """A laser: a clean, bright tone with a falling attack."""
    d = 0.55
    t = t_axis(d)
    e = _beam_env(t)
    f = 1100 + 1400 * np.exp(-30 * t) + 18 * np.sin(2 * np.pi * 32 * t)
    ph = 2 * np.pi * np.cumsum(f) / SR
    tone = np.sin(ph) + 0.6 * np.sin(ph * 1.005) + 0.25 * np.sin(2 * ph)
    sheen = hp(noise(d, 131), 6000) * 0.15
    x = (0.6 * tone + sheen) * e
    return drive(x, 1.4)


def fire_beam_heat():
    """A heat ray: a deep thrum and roaring air, rising."""
    d = 0.6
    t = t_axis(d)
    e = _beam_env(t)
    f = 90 + 60 * np.clip(t / 0.3, 0, 1)
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = 2 * ((ph / (2 * np.pi)) % 1.0) - 1
    thrum = lp(saw, 700) * 1.0
    air = lp(noise(d, 141), 1200, 0.9) * 1.6
    shimmer = bp(noise(d, 142), 2400 + 1200 * t, 6) * 0.8
    x = (thrum + air + shimmer) * e
    return drive(x, 1.8)


def fire_beam_nova():
    """Plasma nova: a sub boom, then a swelling, ring-modulated surge."""
    d = 0.7
    t = t_axis(d)
    e = _beam_env(t)
    boom = sweep(t, 110, 38, k=12) * env(t, 0.002, 8) * 1.1
    f = 220 * (1 + 3 * np.clip(t / 0.3, 0, 1))
    ph = 2 * np.pi * np.cumsum(f) / SR
    surge = np.sin(ph) * np.sin(2 * np.pi * 73 * t) + 0.5 * np.sin(1.5 * ph)
    fizz = bp(noise(d, 151), 3000, 1.0) * 0.5
    x = boom + (0.7 * surge + fizz) * e
    return drive(x, 1.7)


def hit_shot():
    """A heavy round on armor: a deep clang and thump."""
    d = 0.9
    t = t_axis(d)
    thump = sweep(t, 110, 40, k=20) * env(t, 0.001, 12)
    clang = ring(t, [380, 610, 1240, 2150, 3320], [9, 11, 16, 24, 35], [0.5, 0.4, 0.3, 0.2, 0.12])
    crack = hp(noise(d, 161), 1500) * env(t, 0.0005, 45)
    debris = lp(crackle(t, 60, 162, 0.03, 0.4), 4000) * 0.4
    x = 1.0 * thump + 0.9 * clang + 0.8 * crack + debris
    return echo(drive(x, 2.0), delays=((0.07, 0.15), (0.13, 0.07)))


def hit_burst():
    """A light round striking: a tick and a quick ricochet ping."""
    d = 0.3
    t = t_axis(d)
    tick = bp(noise(d, 171), 3200, 1.2) * env(t, 0.0004, 70)
    thud = sweep(t, 260, 120, k=50) * env(t, 0.001, 45) * 0.6
    ping = ring(t, [2900, 4700], [28, 40], [0.25, 0.1], 0.005)
    whee = sweep(t, 3400, 1900, k=12, start=0.02) * env(t, 0.004, 22, 0.02) * 0.12
    return drive(tick + thud + ping + whee, 1.6)


def hit_explosion():
    """Missile or mortar shell going off: a big boom with a debris tail."""
    d = 1.6
    t = t_axis(d)
    boom = sweep(t, 75, 28, k=6) * env(t, 0.003, 4.5) * 1.2
    blast = lp(noise(d, 181), 3500 * np.exp(-5 * t) + 150) * env(t, 0.002, 4.0) * 1.4
    crack = hp(noise(d, 182), 2000) * env(t, 0.0005, 35) * 0.8
    debris = lp(crackle(t, 90, 183, 0.08, 1.0), 3000) * np.exp(-2.5 * t) * 0.6
    x = boom + blast + crack + debris
    return echo(drive(x, 2.4), delays=((0.12, 0.25), (0.22, 0.14), (0.35, 0.07)), lowpass=1200)


def hit_explosion_small():
    """A swarm rocket's small blast."""
    d = 0.7
    t = t_axis(d)
    boom = sweep(t, 130, 55, k=12) * env(t, 0.002, 10) * 0.9
    blast = lp(noise(d, 191), 4500 * np.exp(-9 * t) + 300) * env(t, 0.001, 9) * 1.2
    crack = hp(noise(d, 192), 2500) * env(t, 0.0005, 50) * 0.7
    debris = lp(crackle(t, 60, 193, 0.04, 0.4), 4000) * np.exp(-5 * t) * 0.4
    return drive(boom + blast + crack + debris, 2.0)


def hit_beam():
    """An energy hit: a sizzling burst with a falling zap."""
    d = 0.45
    t = t_axis(d)
    zap = sweep(t, 2400, 380, k=18) * env(t, 0.001, 12) * 0.5
    sizzle = hp(noise(d, 201), 2500) * env(t, 0.001, 14) * 0.7
    sparks = hp(crackle(t, 300, 202, 0.0, 0.3, 0.0006), 3000) * 0.6
    thump = sweep(t, 160, 70, k=30) * env(t, 0.001, 25) * 0.6
    return drive(zap + sizzle + sparks + thump, 1.6)


def hit_slash():
    """A blade biting into armor: a bright metal scrape and ring."""
    d = 0.6
    t = t_axis(d)
    scrape = bp(noise(d, 211), 3200 - 1400 * np.clip(t / 0.12, 0, 1), 3) * adsr(t, 0.002, 0.07, 0.08) * 1.4
    ring_ = ring(t, [1760, 2870, 4310, 6150], [9, 12, 16, 22], [0.35, 0.28, 0.18, 0.1], 0.004)
    chop = sweep(t, 200, 90, k=40) * env(t, 0.001, 30) * 0.6
    sparks = hp(crackle(t, 200, 212, 0.0, 0.15, 0.0006), 4000) * 0.5
    return drive(scrape + ring_ + chop + sparks, 1.5)


def hit_smash():
    """A heavy blow crushing metal: a deep crunch, a low clang, debris."""
    d = 0.9
    t = t_axis(d)
    thump = sweep(t, 85, 32, k=11) * env(t, 0.002, 8) * 1.3
    crunch = lp(noise(d, 221), 1600, 0.8) * env(t, 0.001, 14) * 1.6
    clang = ring(t, [290, 470, 690, 1130], [7, 9, 12, 16], [0.4, 0.35, 0.25, 0.15])
    debris = lp(crackle(t, 120, 222, 0.03, 0.5, 0.002), 2500) * np.exp(-4 * t) * 0.7
    x = thump + crunch + clang + debris
    return echo(drive(x, 2.6), delays=((0.08, 0.16), (0.15, 0.08)), lowpass=1500)


SOUNDS = [
    fire_shot, fire_burst, fire_missile, fire_swarm, fire_mortar,
    fire_spray_fire, fire_spray_acid, fire_spray_frost, fire_spray_steam,
    fire_slash, fire_smash,
    fire_beam_electric, fire_beam_laser, fire_beam_heat, fire_beam_nova,
    hit_shot, hit_burst, hit_explosion, hit_explosion_small, hit_beam, hit_slash, hit_smash,
]


def write_wav(path, x):
    data = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data)


def together(out):
    """Previews in together/: each firing sound with its hit, at the gap the
    animation lands it (a 600 px shot; a burst fires three times)."""
    def rd(n):
        with wave.open(str(out / f"{n}.wav")) as w:
            return np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32767

    def mix(parts):
        length = max(at + len(x) / SR for x, at, _ in parts)
        y = np.zeros(int(length * SR) + 1)
        for x, at, g in parts:
            i = int(at * SR)
            y[i:i + len(x)] += x * g
        return finish(y)

    pairs = {
        "shot": [("fire_shot", 0), ("hit_shot", 600 / 1500)],
        "burst_x3": [(n, k * 0.18 + lag) for k in range(3) for n, lag in (("fire_burst", 0), ("hit_burst", 600 / 1800))],
        "missile": [("fire_missile", 0), ("hit_explosion", 600 / 750)],
        "swarm": [("fire_swarm", 0)] + [("hit_explosion_small", 0.8 + k * 0.09) for k in range(3)],
        "mortar": [("fire_mortar", 0), ("hit_explosion", 0.55)],
        "slash": [("fire_slash", 0), ("hit_slash", 0.12)],
        "smash": [("fire_smash", 0), ("hit_smash", 0.06)],
    }
    for tint in ("electric", "laser", "heat", "nova"):
        pairs["beam_" + tint] = [("fire_beam_" + tint, 0), ("hit_beam", 0.08)]
    (out / "together").mkdir(exist_ok=True)
    for name, parts in pairs.items():
        write_wav(out / "together" / f"{name}.wav", mix([(rd(n), at, 0.8) for n, at in parts]))


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else "build/attack_sfx")
    out.mkdir(parents=True, exist_ok=True)
    only = set(sys.argv[2:])
    for fn in SOUNDS:
        if only and fn.__name__ not in only:
            continue
        x = finish(fn())
        write_wav(out / f"{fn.__name__}.wav", x)
        print(f"{fn.__name__}.wav  {len(x) / SR:.2f}s")
    if not only:
        together(out)


if __name__ == "__main__":
    main()
