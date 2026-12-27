"""Rebuild the Court One procedural foley bank. Optional, not needed to play.

Run from the project root with Python 3.10+, NumPy, SciPy and FFmpeg.
All attacks, room reflections and park ambience use noise and damped modes.
"""
from argparse import ArgumentParser
from pathlib import Path
from subprocess import run
import wave

import numpy as np
from scipy.signal import butter, sosfilt

HERE = Path(__file__).resolve().parent
BANK = HERE.parent / "pc" / "foley"
HZ = 48000
RNG = np.random.default_rng(8089873)


def band(x, lo, hi, hz=HZ, order=2):
    return sosfilt(butter(order, [lo, hi], btype="bandpass", fs=hz, output="sos"), x)


def unit(x):
    return x / max(1.e-12, abs(x).max())


def rms(x):
    return x / max(1.e-12, np.sqrt(np.mean(x*x)))


def noise(t, lo, hi, hz=HZ, order=2):
    return rms(band(RNG.standard_normal(len(t)), lo, hi, hz, order))


def clock(end):
    return np.arange(round(HZ * end)) / HZ


def burst(t, attack, decay, delay=0):
    u = np.maximum(0., t - delay)
    return -np.expm1(-u / attack) * np.exp(-u / decay)


def mode(t, f, attack, decay, drift=0, delay=0):
    u = np.maximum(0., t - delay)
    # At impact the cork compresses. The resonance relaxes as the cork separates.
    phase = f * u + drift * .006 * (1 - np.exp(-u / .006))
    return burst(t, attack, decay, delay) * np.sin(np.pi * 2 * phase)


def shift(x, seconds):
    n = round(seconds * HZ)
    return np.pad(x, (n, 0))[:len(x)]


def dry(stem, t, rate, lo, hi):
    """A sharp string attack, cork compression or sole contact."""
    u = t * rate
    if stem == "hit":
        x = .55*noise(t, 2300, 12400)*burst(u, .00011, .0027)
        x += .44*mode(u, 1960, .00015, .0052, 530)
        x += .29*mode(u, 3380, .00018, .0041, 350, .00036)
    elif stem == "tap":
        x = .31*noise(t, 580, 4800)*burst(u, .00034, .0044)
        x += .66*mode(u, 825, .00051, .0058, 190)
        x += .23*mode(u, 1530, .00023, .004, 210, .0007)
    elif stem == "step":
        x = .62*noise(t, 260, 1170)*burst(u, .0016, .013)
        x += .24*noise(t, 910, 4400)*burst(u, .00038, .005)
        x += .39*mode(u, 207, .0014, .017, 42)
    else:
        raise ValueError(stem)
    return unit(band(x, lo, hi)) * (1 - np.exp(-t/.00026))


def reflect(x, far=False):
    """A hard court and distant fence. Avoid a long indoor reverb tail."""
    early = band(x, 260., 8300. if not far else 5000.)
    out = x + (.18 if not far else .26)*shift(early, .0052 if not far else .0022)
    for ms, gain in [(17.6, -.072), (36.1, .052), (59.5, -.038), (92.3, .019)]:
        for _ in range(4):
            delay = (ms + RNG.uniform(-.65, .65)) * .001
            out += gain * (.62 if not far else .79) * shift(early, delay)
    return out


def save(dest, stem, x, peak=.86):
    x = band(x, 55., 17200.)
    n = min(1440, len(x)//7)
    x[-n:] *= np.linspace(1., 0., n)**2
    x[:8] *= np.linspace(0., 1., 8)
    data = np.rint(32767 * peak * unit(x)).astype("<i2")
    with wave.open(str(dest / f"{stem}.wav"), "wb") as out:
        out.setparams((1, 2, HZ, len(x), "NONE", "not compressed"))
        out.writeframes(data.tobytes())


def impacts(dest):
    t = clock(.345)
    for stem, effort, freq, rate in [("smash",1.,1032.,.985), ("drive",.68,1117.,1.07),
                                     ("touch",.16,1196.,1.03), ("edge",.38,826.,.90)]:
        # Dry fibre and cork clicks keep their irregular texture.
        click = dry("hit", t, rate, 430, 11400)
        felt = dry("tap", t, rate*.968, 360, 8100)
        x = ((.18 + .86*effort)*click + (.88-.64*effort)*felt) * np.exp(-t/.173)
        # Frame, cork and string-bed partials decay independently. No sustained notes.
        x += (.112+.075*effort)*mode(t, 438-107*effort, .00059, .0107, 142, .00054)
        x += (.035+.13*effort)*mode(t, 248, .0012, .015, 31, .0011)
        x += (.12+.11*effort)*mode(t, freq, .00083, .011+.012*effort, 87, .00078)
        x += (.083+.11*effort)*mode(t, 1.527*freq, .00054, .007+.012*effort, 52, .0011)
        x += (.043+.073*effort)*mode(t, 2.419*freq, .00034, .012, 90, .00184)
        x += (.07+.096*effort)*noise(t, 2050, 10300) * burst(t,.00015,.0053,.0004)
        x += (.034+.077*effort)*noise(t, 250, 2350) * burst(t,.00048,.0125)
        if stem == "smash":
            # Two string families and quick recoil of the frame. These
            # partials should die out before the first fence reflection.
            x += .061*mode(t,1020,.0027,.034,20,.0013)
            x += .058*mode(t,1585,.0013,.026,16,.0021)
            x += .051*mode(t,2780,.0003,.014,12,.0022)
            x += .071*mode(t,3371,.0003,.012,32,.0009)
            x += .16*shift(click,.0047)
        if stem == "edge":
            x += .26*mode(t, 715, .00044, .018, 56, .002)
            x = band(x, 230, 5000)
        # Fast feather skirts produce a short flutter after the cork strike.
        flutter = 1 + .26*np.cos(2*np.pi*(132*t - 114*t*t))
        x += .035*effort*noise(t,1200,7500)*burst(t,.008,.043,.006)*flutter
        x = np.tanh(x*(1.29+.85*effort))
        save(dest, stem, reflect(x))
        # Bake a softer reflection and high-frequency rolloff on the far side.
        save(dest, stem+"_far", reflect(band(x, 245., 6000., order=3), True))


def passes(dest):
    t = clock(.245)
    # The racket rises, sweeps past the ear and decelerates abruptly.
    # Keep a broad, noisy spectrum rather than a pitched arcade whistle.
    u = (t-.049)/.041
    reach = np.exp(-u**2 / np.where(u < 0, .32, 1.18))
    after = burst(t,.012,.046,.056)
    body = noise(t, 187, 776, order=3)
    edge = noise(t, 985, 3810)
    air = noise(t, 1930, 9420)
    x = (.58*body + .35*edge + .15*air) * reach
    x += (.18*body + .11*air) * after
    save(dest, "swish", x)
    save(dest, "brush", (.28*body+.42*edge+.19*air)*np.exp(-u*u/.41) + .16*after*edge)
    t = clock(.16)
    skirt = 1+.21*np.sin(2*np.pi*(114*t-87*t*t))
    save(dest, "skirt", noise(t, 1500, 7900) * skirt * burst(t,.029,.025))


def court(dest):
    t = clock(.29)
    for name, weight, hard in [("step", .53, .38), ("push", .35, .88),
                               ("land", 1., .56), ("brake", .78, .91)]:
        # Shoe contact, sole compression and push-off.
        transient = dry("step", t, 1.18-.29*weight, 155, 5700)
        x = .64*transient * np.exp(-t/.081)
        x += (.032+.17*weight**3)*mode(t, 129-23*weight,.003,.014,54,.003)
        x += .052*mode(t, 215, .0018,.016,30,.001)
        x += .19*noise(t,117,623)*burst(t,.003,.021,.002)
        x += .084*noise(t,410,2120)*burst(t,.003,.012,.0008)
        x += .092*hard*noise(t,1450,7000)*burst(t,.004,.023,.002)
        if name in ("brake", "push"):
            # Brief non-periodic rubber friction on a cut or a jump.
            z = np.maximum(t-.013, 0.)
            glass = (1870 + 240*hard) * z + 1270*z*z + .032*np.sin(184*z)
            scuff = .46*noise(t, 1170, 3100) + .54*noise(t, 420, 1400)
            x += .21*scuff*burst(z,.008,.044)
            if name=="brake":
                x += .118*np.sin(2*np.pi*glass)*burst(z,.011,.040)*(1+.35*np.sin(292*z))
        if name=="land":
            x += .25*noise(t,125,470)*burst(t,.004,.021,.019)
        if name=="step":
            x += .13*noise(t,340,1180)*burst(t,.007,.017,.022)
            x += .042*noise(t,1310,4850)*burst(t,.004,.025,.017)
        save(dest, name, np.tanh(reflect(x)*1.2))
    # Lightweight cork tip bounces once. A net leaves a short fabric tick.
    x = .38*mode(t,632,.00042,.009,92)+.22*mode(t,1290,.00034,.005,36)
    x += .15*noise(t,830,5870)*burst(t,.00032,.005)
    x += .25*shift(x,.115)
    save(dest,"floor",reflect(x))
    x = .18*mode(t,245,.001,.019,67)+.25*mode(t,718,.00088,.012,121)
    x += .39*noise(t,520,3730)*burst(t,.0017,.014)
    x += .12*noise(t,1950,6710)*burst(t,.003,.034,.01)
    save(dest,"net",reflect(x))
    save(dest,"slide",noise(t,218,2600)*burst(t,.019,.051) +
         .45*noise(t,83,328)*burst(t,.011,.041,.008))
    # Tactile menu switch.
    t = clock(.084)
    x = mode(t,1195,.00052,.0048,164)+.49*mode(t,603,.00076,.009,76)
    x += .34*noise(t,1010,6520)*burst(t,.00032,.0035)
    save(dest,"ui",x+.24*shift(x,.013))


def park(dest):
    """Looped stereo foliage with intermittent, far-away songbird calls."""
    rate, length, cross = 32000, 44, 2
    n = rate * (length+cross)
    t = np.arange(n) / rate
    shared = .51*noise(t,85,396,rate) + .29*noise(t,350,1150,rate)
    breeze = .75+.16*np.sin(.572*t+.715)+.105*np.sin(.31*t)+.12*np.sin(1.389*t)
    output = np.zeros((n,2))
    for side in (0, 1):
        slow = .71+.19*np.sin(.689*t+side)+.16*np.cos(1.049*t-side)
        leaves = noise(t,1700,7200,rate)
        rustle = noise(t,635,3400,rate)
        gust = .2*rms(band(RNG.standard_normal(n), 1., 16.,rate)) + .88
        x = shared*breeze + .16*noise(t,106,560,rate)
        x += slow*(.29*rustle + .15*leaves)*gust
        x += .18*noise(t,411,5550,rate)
        output[:,side] = x
    # Irregular duration, slope, spacing and azimuth. No regular song pattern.
    for start, side, base, level in [(3.24,-.54,2471,1.33), (7.73,.38,3370,.89),
            (14.12,.25,2930,1.26), (18.47,-.68,2217,.68), (23.64,.37,2638,1.08),
            (31.04,-.27,3241,1.1), (33.85,.72,2350,.96), (41.43,.29,3115,1.03)]:
        at = start
        for i in range(RNG.integers(2,5)):
            dur = RNG.uniform(.059,.183)
            pos = int(at*rate)
            u = np.arange(round(dur*rate))/rate
            p = u/dur
            env = np.sin(np.pi*p)**1.14 * np.exp(-p*.78)
            f0 = base * RNG.uniform(.928,1.052)
            hz = f0*(1+RNG.uniform(-.24,.18)*p + .082*np.sin(5.7*p) + .015*np.sin(40*p))
            phase = 2*np.pi*np.cumsum(hz)/rate
            y = (np.sin(phase)+.071*np.sin(2*phase)+.08*noise(u,1610,3980,rate))*env
            pan = np.array([1.-side*.62,1.+side*.62])
            output[pos:pos+len(y)] += y[:,None]*pan*(level*RNG.uniform(.72,1.14))
            at += dur+RNG.uniform(.065,.254)
    c = cross*rate
    weight = np.arange(c)[:,None]/c * np.pi/2
    output[:c] = output[:c]*np.sin(weight) + output[-c:]*np.cos(weight)
    output = rms(output[:-c]) * .081
    run(["ffmpeg","-v","error","-nostdin","-y","-f","f32le","-ar",str(rate),"-ac","2",
         "-i","pipe:","-map_metadata","-1","-c:a","libvorbis","-q:a","3",
         str(dest/"park.ogg")], input=output.astype("<f4").tobytes(), check=True)


def main():
    p = ArgumentParser(description=__doc__)
    p.add_argument("--output", type=Path, default=BANK)
    dest = p.parse_args().output
    dest.mkdir(exist_ok=True, parents=True)
    impacts(dest)
    passes(dest)
    court(dest)
    park(dest)
    print(f"Built {len(list(dest.glob('*.wav')))} one-shots and the 44-second park loop in {dest}")


if __name__ == "__main__":
    main()
