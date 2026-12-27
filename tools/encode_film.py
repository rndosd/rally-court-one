"""Encode a 60 Hz Godot take with its synchronised shot and footwork cues.

Usage: python3 tools/encode_film.py path/to/capture output.mp4
Requires Python 3.10+, NumPy and FFmpeg with libx264 and AAC.
"""
from argparse import ArgumentParser
import json
from pathlib import Path
from subprocess import run, check_output
from tempfile import TemporaryDirectory

from sound_film import render


TITLES = ["단식 경기", "복식 경기", "리턴 훈련", "사이드라인 도전", "첫 세 구 배우기"]


def chapters(timeline):
    fps = timeline["fps"]
    assert fps == 60
    rows = [";FFMETADATA1", "title=Rally Court One   /   1인칭 배드민턴",
            "comment=Godot PC gameplay | scripted controls | 1x"]
    cursor = 0
    for take in timeline["charts"]:
        assert take["start"] == cursor
        cursor += take["length"]
        title = TITLES[take["mode"]]
        if take.get("showcase"):
            title = title.replace("경기", "시범")
        if take.get("direct"):
            title += " · 직접 이동"
        rows += ["[CHAPTER]", "TIMEBASE=1/60", f'START={take["start"]}',
                 f"END={cursor}", "title=" + title]
    assert cursor == timeline["frames"]
    return "\n".join(rows) + "\n"


def main():
    cmd = ArgumentParser(description=__doc__)
    cmd.add_argument("directory", type=Path)
    cmd.add_argument("output", type=Path)
    cmd.add_argument("--threads", type=int, default=3)
    cmd.add_argument("--crf", type=int, default=18)
    args = cmd.parse_args()
    data = json.loads((args.directory / "film.json").read_text(encoding="utf-8-sig"))
    for i in range(data["frames"]):
        frame = args.directory / f"{i:05d}.jpg"
        if not frame.is_file() or frame.stat().st_size == 0:
            cmd.error(f"missing frame {frame}")
    duration = data["frames"] / data["fps"]
    opts = ["ffmpeg", "-hide_banner", "-nostdin", "-v", "error", "-xerror", "-threads", str(args.threads)]
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent) as work:
        out = Path(work) / "film.mp4"
        audio = Path(work) / "mix.wav"
        meta = Path(work) / "chapters.ffmeta"
        meta.write_text(chapters(data), encoding="utf-8")
        render(data["marks"], audio, duration)
        run(opts + ["-framerate", "60", "-start_number", "0", "-i", args.directory / "%05d.jpg",
                    "-i", audio, "-f", "ffmetadata", "-i", meta,
                    "-map", "0:v", "-map", "1:a", "-map_metadata", "2", "-map_chapters", "2",
                    "-vf", "scale=in_range=full:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709,format=yuv420p",
                    "-c:v", "libx264", "-crf", str(args.crf), "-preset", "fast", "-threads", str(args.threads),
                    "-colorspace", "bt709", "-color_trc", "bt709", "-color_primaries", "bt709",
                    "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart",
                    "-t", f"{duration:.8f}", out], check=True)
        run(opts + ["-i", out, "-map", "0:v", "-map", "0:a", "-f", "null", "-"], check=True)
        detail = json.loads(check_output(["ffprobe", "-v", "error", "-show_streams", "-show_chapters",
                                          "-of", "json", out]))
        video, sound = detail["streams"][:2]
        assert int(video["nb_frames"]) == data["frames"] and video["avg_frame_rate"] == "60/1"
        assert abs(float(sound["duration"]) - duration) < 1/60
        assert len(detail["chapters"]) == len(data["charts"])
        print(video["width"], video["height"], video["nb_frames"], video["avg_frame_rate"],
              sound["sample_rate"], sound["channels"], duration, out.stat().st_size)
        for chapter in detail["chapters"]:
            print(chapter["start_time"], chapter["end_time"], chapter["tags"]["title"])
        out.replace(args.output)


if __name__ == "__main__":
    main()
