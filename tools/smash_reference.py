"""Estimate angles from published jump-smash plots with Python 3, NumPy and Pillow.

Adapted from figures 3–7 by Yuvaraj Ramasamy, Yeap Ming Wei, Harley Towler
and Mark King (2025), https://doi.org/10.3390/app15020844 .
Figures licensed under CC BY 4.0, https://creativecommons.org/licenses/by/4.0/ .
Outputs approximate points midway between the two plotted group means, in
the authors' axis conventions. These are not raw motion capture or rig angles.
"""
import argparse
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from urllib.request import Request, urlopen

import numpy as np
from PIL import Image

BASE = "https://pub.mdpi-res.com/applsci/applsci-15-00844/article_deploy/html/images/"
PHASES = (10, 30, 50, 60, 70, 75, 80, 85, 90, 95, 100)
# Manually calibrated on the original PNG left panels. Horizontal pixels 0–100%,
# vertical pixels top–bottom, corresponding ordinates in degrees, SHA-256 of decoded RGB pixels.
PLOTS = {
    3: (376, 1429, 128, 1216, -60, -120, "98c11d7d5bea860dd9f17befc27c97c76b2542d9f3759f0c3b6bde9dd17c7fe0"),
    4: (180, 1286, 125, 1213, 20, -40, "57aabad59c80c34a19529e67f58db1fa6e22da6dc9b456626b8c54075cbc3468"),
    5: (208, 1323, 122, 1210, -40, -180, "99872b58588b9908e2698749452150663a3caaf7b26894eb3d3fde32fc8f64e6"),
    6: (211, 1317, 127, 1214, 140, 0, "27a2aadab8366d4d92ff2e660ca90c827da311095aa49e840e0d3c0da40f5038"),
    7: (185, 1312, 121, 1197, 20, -60, "be31d34b669126ae7baeaae0fcf6367a1ce32a0ca87b847154dc4e0d22917d0d"),
}


def samples(figure, input_dir=None):
    x0, x1, y0, y1, top, bottom, expected = PLOTS[figure]
    filename = f"applsci-15-00844-g00{figure}.png"
    if input_dir:
        data = (input_dir / filename).read_bytes()
    else:
        request = Request(BASE + filename, headers={"User-Agent": "RallyCourtOne Research"})
        with urlopen(request, timeout=45) as response:
            data = response.read(500_000)
    with Image.open(BytesIO(data)) as image:
        # The publisher delivers multiple lossless PNG encodings of the same pixels.
        if image.width > 3000 or image.height > 1500:
            raise ValueError(f"Unexpected size in figure {figure}")
        rgb = np.asarray(image.convert("RGB"))
        if sha256(rgb.tobytes()).hexdigest() != expected:
            raise ValueError(f"Unexpected figure {figure}. Check the source and axis calibration.")
        red, green, blue = rgb[y0:y1 + 1, x0:x1 + 1].astype(np.int16).transpose(2, 0, 1)

    # Select dark, saturated red/blue traces while rejecting pale SD shading and axes.
    estimates = []
    for threshold in (65, 75, 85):
        mask = (green < threshold) & (np.maximum(red, blue) - green >= 40)
        x = np.flatnonzero(mask.any(axis=0))
        if len(x) < 0.99 * (x1 - x0) or x[-1] < x1 - x0 - 2:
            raise ValueError(f"Missing trace in figure {figure}")
        y_first = mask[:, x].argmax(axis=0)
        y_last = y1 - y0 - mask[::-1, x].argmax(axis=0)
        degrees = top + (bottom - top) * (y_first + y_last) / (2 * (y1 - y0))
        estimates.append(np.interp(PHASES, x * 100 / (x1 - x0), degrees))
    if np.ptp(estimates, axis=0).max() > 1:
        raise ValueError(f"Unstable trace in figure {figure}")
    return estimates[1]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input-dir", type=Path, help="Directory of offline PNGs")
    args = parser.parse_args()
    angles = [samples(i, args.input_dir) for i in PLOTS]
    print("phase_pct,shoulder_elevation,shoulder_plane,shoulder_rotation,elbow,trunk_x_factor")
    for row in zip(PHASES, *angles):
        print(",".join(str(round(float(v))) for v in row))
