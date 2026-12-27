"""Prepare assets in a fresh web export tree. Never run on the PC project."""
import re
import subprocess
import tempfile
import unicodedata
from pathlib import Path

FONTS = {"Racket.ttf": "Court Display", "Pretendard-Medium.ttf": "Court Text"}
SOURCE_EXTENSIONS = {".gd", ".tscn", ".tres", ".godot", ".txt", ".csv", ".json", ".po", ".cfg"}
ESCAPE = re.compile(r"\\(?:u([0-9a-fA-F]{4})|U([0-9a-fA-F]{6}))")


def repertoire(pc):
    # Include literal text (even comments), escaped code points and dynamic
    # numbers/keys. No user-authored names or chat in this offline game.
    chars = set(range(32, 127))
    for path in pc.rglob("*"):
        if path.suffix not in SOURCE_EXTENSIONS or not path.is_file():
            continue
        text = path.read_text(encoding="utf-8-sig")
        chars.update(ord(c) for c in text if c.isprintable())
        chars.update(ord(c) for c in unicodedata.normalize("NFC", text) if c.isprintable())
        for escape in ESCAPE.finditer(text):
            value = int(escape[1] or escape[2], 16)
            if chr(value).isprintable():
                chars.add(value)
    return chars


def trim_font(path, family, required, license_text):
    try:
        from fontTools import subset
        from fontTools.ttLib import TTFont
    except ImportError:
        raise SystemExit("Web builds require fonttools. Install with python3 -m pip install fonttools==4.61.1")
    font = TTFont(path, recalcTimestamp=False)
    mapping = font.getBestCmap()
    missing = required.difference(mapping)
    if missing:
        raise ValueError(f"{path.name} lacks characters {sorted(map(chr, missing))!r}")
    # Keep layout closure, kerning, instructions, glyph IDs and all name
    # records. Preserve the copyright and include the complete OFL notice.
    options = subset.Options(layout_features=["*"], retain_gids=True,
                             name_IDs=["*"], name_languages=["*"],
                             legacy_kern=True, notdef_outline=True)
    worker = subset.Subsetter(options=options)
    worker.populate(unicodes=required)
    worker.subset(font)
    replacements = {1: family, 3: family + " Web 1.0", 4: family,
                    6: family.replace(" ", ""), 13: license_text, 16: family,
                    25: family.replace(" ", "")}
    for entry in font["name"].names:
        if entry.nameID in replacements:
            entry.string = replacements[entry.nameID].encode(entry.getEncoding())
    font.save(path)
    with TTFont(path) as saved:
        # Missing outlines can silently fall through to an OS font.
        kept = saved.getBestCmap()
        for cp in required:
            if cp not in kept or saved.getGlyphID(kept[cp]) == 0:
                raise ValueError(f"{path.name} lost U+{cp:04X}")
        if saved["name"].getDebugName(13) != license_text:
            raise ValueError(f"{path.name} lost its OFL notice")


# Keep the PC master files untouched. Godot supplies the same Zstd codec
# that its single-threaded Web runtime uses to open these resources.
RESOURCES = (
    "gear/kit.res", "athlete/bank.res", "athlete/jersey.res", "athlete/kit.res",
    "athlete/rackethand.res", "athlete/strings.res",
    "athlete/print0.res", "athlete/print1.res", "athlete/print2.res",
)


def packed_resources(source, *, base_only=False):
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="CourtResourceStaging"\n'
            '[compression]\nformats/zstd/compression_level=16\n', encoding="utf-8")
        for name in RESOURCES:
            (work / name).parent.mkdir(exist_ok=True)
            (work / name).write_bytes(source[name])
        helper = Path(__file__).resolve().with_name("web_resources.gd")
        options = ["--base-only"] if base_only else []
        run = subprocess.run(["godot", "--headless", "--single-threaded-scene",
                              "--audio-driver", "Dummy", "--path", str(work), "-s", str(helper),
                              "--", *options, *RESOURCES], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if run.returncode or "ERROR:" in run.stdout:
            raise SystemExit(run.stdout)
        return {name: (work / name).read_bytes() for name in RESOURCES}


SKY = "park/sky.gdshader"


def sky_for_web(shader):
    # The web sky samples level zero only. A sampler still requiring
    # mipmaps can make a texture with a single level incomplete in WebGL.
    sampler = b"uniform sampler2D woodland : source_color, filter_linear_mipmap, repeat_enable;"
    sample = b"textureLod(woodland,vec2(u,v),mix(.65+1.06*crown,0.,web_detail))"
    if shader.count(b"woodland") != 2 or sampler not in shader or sample not in shader:
        raise ValueError("Review web sky sampling")
    return shader.replace(sampler, sampler.replace(b"filter_linear_mipmap", b"filter_linear"))


def prepare(pc, license_path):
    if pc.resolve() == Path(__file__).resolve().parents[1] / "pc" or (pc / ".godot").exists():
        raise ValueError("Only prepare a fresh, unimported copy")
    settings = pc / "park/canopy.jpg.import"
    old = settings.read_text(encoding="utf-8")
    new, count = re.subn(r"(?m)^process/size_limit=0$", "process/size_limit=2048", old)
    if count != 1:
        raise ValueError("Review new canopy import settings")
    new, count = re.subn(r"(?m)^mipmaps/generate=true$", "mipmaps/generate=false", new)
    if count != 1 or 'sky_paint.set_shader_parameter("web_detail",1.)' not in (pc / "main.gd").read_text(encoding="utf-8"):
        raise ValueError("Review web sky mipmap settings")
    sky = pc / SKY
    sky.write_bytes(sky_for_web(sky.read_bytes()))
    settings.write_text(new, encoding="utf-8")
    chars = repertoire(pc)
    notice = license_path.read_text(encoding="utf-8")
    for filename, family in FONTS.items():
        trim_font(pc / "assets" / filename, family, chars, notice)
    source = {name: (pc / name).read_bytes() for name in RESOURCES}
    packed = packed_resources(source)
    for name, data in packed.items():
        (pc / name).write_bytes(data)
    print("Resource bytes saved:", sum(len(source[k]) - len(packed[k]) for k in packed))
    print("Web assets:", len(chars), "code points in each Korean font, 2048px panorama")
