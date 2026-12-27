"""Render the Court One event stream as 48 kHz stereo WAV.

Call ears.set_capture(true) before filming. After each output frame collect
ears.get_marks(frame_index / float(fps)). Pass either their flat array and
--duration in seconds, or a JSON object with "marks", "frames" and "fps".
Only FFmpeg and NumPy are needed. No audio device or installed game is used.
"""
from argparse import ArgumentParser
from functools import lru_cache
from pathlib import Path
from subprocess import check_output
from tempfile import NamedTemporaryFile
import json
import math
import wave

import numpy as np


BANK = Path(__file__).resolve().parents[1] / "pc" / "foley"
RATE = 48000
PARK_DB = -18.0


@lru_cache(maxsize=32)
def source(name):
    if not isinstance(name, str) or not name.replace("_", "").isalpha():
        raise ValueError(f"Invalid sample name {name!r}")
    with wave.open(str(BANK / (name+".wav")), "rb") as wav:
        assert wav.getnchannels() == 1 and wav.getframerate() == RATE and wav.getsampwidth() == 2
        return np.frombuffer(wav.readframes(wav.getnframes()), "<i2").astype(float)/32768.


@lru_cache(maxsize=1)
def park():
    data = check_output(["ffmpeg", "-v", "error", "-nostdin", "-i", BANK/"park.ogg",
                         "-ar", str(RATE), "-ac", "2", "-f", "f32le", "pipe:"])
    field = np.frombuffer(data, "<f4").reshape(-1,2)
    if abs(len(field) - 44*RATE) > RATE//100:
        raise ValueError("Unexpected park loop duration")
    return field * 10**(PARK_DB/20.0)


def mix(marks, seconds, park_gain=1.0):
    if not math.isfinite(seconds) or seconds <= 0:
        raise ValueError("A positive duration is required")
    count = round(seconds * RATE)
    output = np.zeros((count,2),dtype=np.float32)
    field = park() if park_gain else None
    state = True
    cursor = 0
    position = 0

    def fill(end):
        nonlocal cursor, position
        if field is None or not state:
            cursor = end
            return
        while end > cursor:
            n = min(end-cursor, len(field)-position)
            output[cursor:cursor+n] += park_gain*field[position:position+n]
            cursor += n
            position = (position+n) % len(field)

    # Fill the stereo park only while audio is enabled. Keep its playback
    # position while paused. Menu clicks are allowed during a game pause.
    for row in sorted(marks, key=lambda m:float(m["seconds"])):
        at = round(float(row["seconds"]) * RATE)
        if at < 0:
            raise ValueError(f"Negative mark time {row}")
        if at >= count:
            continue
        if row["type"] == "state":
            fill(at)
            state = bool(row["park"])
            if not state:
                n = min(at, round(RATE*.006))
                output[at-n:at] *= np.linspace(1.,0.,n)[:,None]
                # Stop ringing one-shots when the in-game player stops.
                output[at:min(at+RATE, count)] = 0.
            continue
        mono = source(row["key"])
        level, pitch, pan = (float(row[k]) for k in ("db","pitch","stereo"))
        if not -100 <= level <= 0 or not .45 <= pitch <= 2 or not -1 <= pan <= 1:
            raise ValueError(f"Out-of-range event {row}")
        n = min(count-at, math.ceil(len(mono)/pitch))
        data = np.interp(pitch*np.arange(n),np.arange(len(mono)),mono,right=0.)
        gain = (10**(level/20.))*np.array([1.-pan,1.+pan])
        output[at:at+n] += data[:,None]*gain
    fill(count)
    return output


def protect(samples):
    """One master gain for the full take. No gain pumping between strokes."""
    peak = float(np.abs(samples).max())
    if not np.isfinite(peak):
        raise ValueError("Non-finite audio")
    samples *= min(1., .925 / max(peak, 1.e-6))
    fade_in = min(len(samples), round(.012*RATE))
    fade_out = min(len(samples), round(.19*RATE))
    samples[:fade_in] *= np.linspace(0.,1.,fade_in)[:,None]
    samples[-fade_out:] *= np.linspace(1.,0.,fade_out)[:,None]
    return samples


def write(path, samples):
    path.parent.mkdir(exist_ok=True, parents=True)
    with NamedTemporaryFile(dir=path.parent, delete=False) as handle:
        tmp = Path(handle.name)
        with wave.open(handle, "wb") as out:
            out.setparams((2, 2, RATE, len(samples), "NONE", "not compressed"))
            out.writeframes(np.rint(32767*samples).astype("<i2").tobytes())
    tmp.replace(path)


def render(marks, output, seconds, park_gain=1.):
    data = protect(mix(marks, seconds, park_gain))
    write(output, data)
    peak = 20*math.log10(max(1.e-7, float(np.abs(data).max())))
    print(f"{output} · {RATE} Hz stereo · {len(data)} samples · {len(marks)} marks · peak {peak:.2f} dBFS")


def main():
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("timeline", type=Path)
    cli.add_argument("-o", "--output", type=Path, required=True)
    cli.add_argument("--duration", type=float, help="exact length of the shot in seconds")
    cli.add_argument("--no-park", action="store_true", help="one-shots only, useful for diagnostics")
    args = cli.parse_args()
    timeline = json.loads(args.timeline.read_text(encoding="utf-8-sig"))
    seconds = args.duration
    if isinstance(timeline, dict):
        if seconds is None:
            seconds = timeline.get("duration")
            if seconds is None and "frames" in timeline:
                seconds = float(timeline["frames"])/float(timeline.get("fps",60))
        timeline = timeline["marks"]
    if seconds is None:
        cli.error("specify --duration or provide frames and fps")
    render(timeline, args.output, float(seconds), 0. if args.no_park else 1.)


if __name__ == "__main__":
    main()
