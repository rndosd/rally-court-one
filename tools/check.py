"""Run Court One from source. Import the Godot project once before this script."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

BASE = Path(__file__).resolve().parents[1]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--godot", default="godot")
    cli.add_argument("--deep", action="store_true")
    cli.add_argument("--jobs", type=int, default=1, help="Concurrent headless Godot processes")
    cli.add_argument("--logs", type=Path, default=BASE / "build" / "logs")
    opts = cli.parse_args()
    if opts.jobs < 1:
        cli.error("--jobs must be positive")
    opts.logs.mkdir(exist_ok=True, parents=True)
    command = [opts.godot, "--headless", "--single-threaded-scene",
               "--audio-driver", "Dummy", "--path", str(BASE / "pc")]
    runs = [("self", None, ["--self-test"])]
    with TemporaryDirectory() as tmp:
        for name in ("intro", "screens", "cadence", "showcase", "targets", "skill", "gear", "gear_stroke",
                     "gear_touch", "swing_trace", "body_swing",
                     "gaze", "gaze_return", "athlete", "mesh_clearance", "sound", "timing", "read_pose", "reading", "read_series",
                     "read_causality", "read_chase", "read_outcome", "read_long", "read_repeat", "read_touch_streak", "read_direct_streak", "review", "sightline",
                     "pace", "body_grip", "step_turn", "stroke_cues", "stroke_chain", "stroke_flight", "smash_recovery", "landing",
                     "opponent_sight", "doubles_guard", "guard_sight", "point_view",
                     "touch", "steering", "step_hint", "opening", "rally_hint", "turn_tap", "low_window", "short_step", "net_approach", "stick_start",
                     "running_backhand", "touch_intent", "touch_flight", "doubles_service", "match_points", "display", "display_lobby",
                     "thumb_space"):
            args = []
            if name in ("intro", "screens", "cadence", "showcase"):
                args = [str(Path(tmp) / name), "--studio"]
            elif name in ("swing_trace", "body_swing"):
                args = ["--studio", str(Path(tmp) / name)]
            elif name == "steering":
                args = ["--trial"]
            elif name in ("touch", "review", "match_points", "display_lobby", "read_causality",
                          "read_series", "read_chase", "read_outcome", "read_long", "read_repeat", "read_touch_streak", "read_direct_streak", "gaze_return"):
                args = ["--studio"]
            elif opts.deep and name in ("gaze", "athlete", "gear_stroke", "gear_touch", "stroke_flight", "smash_recovery", "landing"):
                args = ["--deep"]
            runs.append((name, name, args))
        runs.append(("direct_capture", "direct_capture", ["--studio", str(Path(tmp) / "direct"), "--dry"]))
        if opts.deep:
            runs.append(("clarity-plan", "display_clarity", ["--studio", "--plan"]))
            runs += [("timing-mirror", "timing", ["--mirror"]), ("device", "sound", ["--device"])]

        def execute(case):
            name, script, args = case
            run = command.copy()
            if opts.jobs > 1:
                # Keep simultaneous launches from rotating the same Godot log.
                run += ["--log-file", str(Path(tmp) / (name+".godot.log"))]
            if script:
                run += ["-s", f"../tests/{script}.gd"]
            if args:
                run += ["--", *args]
            log = opts.logs / (name+".log")
            print("Testing", name, flush=True)
            try:
                with log.open("wb") as out:
                    proc = subprocess.run(run, timeout=420, stdout=out, stderr=subprocess.STDOUT)
            except subprocess.TimeoutExpired:
                print("FAIL", name, "timed out", flush=True)
                return name
            message = log.read_text(encoding="utf-8", errors="replace").strip()
            errors = re.search(r"(?m)^(?:SCRIPT ERROR|ERROR:|SHADER ERROR|.*\bFAIL\b)", message)
            if proc.returncode or errors or not message:
                print("FAIL", name, message[-1000:], flush=True)
                return name
            print(message.splitlines()[-1][:210], flush=True)
            return None

        with ThreadPoolExecutor(max_workers=opts.jobs) as pool:
            failures = [name for name in pool.map(execute, runs) if name]
    print(len(runs), "suites;", len(failures), "failed", failures, flush=True)
    raise SystemExit(int(bool(failures)))


if __name__ == "__main__":
    main()
