"""Export the playable web client from a temporary copy of the Godot project."""
import hashlib
import shutil
import subprocess
import tempfile
from pathlib import Path

from web_assets import prepare

ROOT = Path(__file__).resolve().parents[1]


def main():
    version = subprocess.check_output(["godot", "--version"], text=True).strip()
    if not version.startswith("4.7.2.stable.official."):
        raise SystemExit(f"Use Godot 4.7.2 stable official, found {version}")
    build = ROOT / "build"
    build.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=build) as tmp:
        pc = Path(tmp) / "pc"
        output = Path(tmp) / "web"
        output.mkdir()
        shutil.copytree(ROOT / "pc", pc, ignore=shutil.ignore_patterns(
            ".godot", "export_credentials.cfg", "*.tmp", "*.log"))
        prepare(pc, ROOT / "licenses" / "pretendard.txt")
        for stage in (["--import"], ["--export-release", "Web", str(output / "index.html")]):
            run = subprocess.run(["godot", "--headless", "--path", str(pc), *stage],
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            if run.returncode or "ERROR:" in run.stdout:
                raise SystemExit(run.stdout)
        html = output / "index.html"
        page = html.read_text(encoding="utf-8")
        if page.count("__COURT_PACK__") != 1:
            raise SystemExit("Missing cache key in the web shell")
        for name in ("index.pck", "index.wasm", "index.js"):
            if not (output / name).stat().st_size:
                raise SystemExit(f"Empty file: {name}")
        revision = hashlib.sha256((output / "index.pck").read_bytes()).hexdigest()[:16]
        page = page.replace("__COURT_PACK__", revision)
        page = page.replace("</head>", '<link rel="license" href="LICENSE">\n</head>')
        html.write_text(page, encoding="utf-8", newline="\n")
        for item in ("LICENSE", "THIRD_PARTY.md"):
            shutil.copy2(ROOT / item, output / item)
        shutil.copytree(ROOT / "licenses", output / "licenses")
        shutil.copytree(output, build / "web", dirs_exist_ok=True)
        print(f"Built build/web/index.html (pack {revision})")


if __name__ == "__main__":
    main()
