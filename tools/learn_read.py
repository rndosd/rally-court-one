"""Train the two-axis, mirror-equivariant Court One preparation reader.

No player data, downloads or ML runtime. Python 3.10+, NumPy 1.24+.
Run from the project root. python3 tools/learn_read.py --compare --report build/reader.json
The default weights path is pc/read/weights.gd. --evaluate skips writing weights.
"""
import os
for name in ("OPENBLAS_NUM_THREADS", "VECLIB_MAXIMUM_THREADS", "MKL_NUM_THREADS", "OMP_NUM_THREADS"):
    os.environ[name] = "1"

import argparse
import json
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
SHAPES = (12, 12, 8, 8, 2)
FORECAST = 9  # ticks of the 120 Hz game clock, equivalent to three samples at 40 Hz
AUX_WEIGHT = .45
FIRST_SEED = 35


def ease(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def encode_window(channel, load, active):
    """One axis of each grip. Do not let a head/foot/ball coordinate encode the label."""
    a = np.where(active, channel, 0)
    return np.column_stack((a, 3 * (a[:, -1] - a[:, -2]), 3 * (a[:, -2] - a[:, -3]),
                            active.mean(axis=1), load)).astype(np.float32)


def population(seed, players, attempts=48):
    """Each profile has independent timing, feint frequency, curvature and jitter.
    One observation time per gesture, with a distinct hidden target-only future.
    """
    r = np.random.default_rng(seed)
    n = players * attempts
    profile = lambda lo, hi: np.repeat(r.uniform(lo, hi, players), attempts)
    hold = np.clip(np.rint(profile(19, 53) + r.normal(0, 8, n)), 10, 69).astype(int)
    delay = np.clip(np.rint(profile(0, 10) + r.normal(0, 2, n)), 0, hold - 5)
    ramp = np.clip(np.rint(profile(5, 22) + r.normal(0, 3, n)), 3, hold - delay)
    curve = profile(.55, 1.7)
    jitter = profile(.001, .085)
    feint_rate = profile(.015, .27)
    linear = r.random(n) < profile(0, 1)
    # A mix of normal strokes, indecision, stationary grips and very late changes.
    strength = r.uniform(.08, 1, n)
    strength[r.random(n) < .33] = 1
    strength[r.random(n) < .16] = 0
    change = (r.random(n) < feint_rate) & (strength > 0) & (hold >= 19)
    switch = hold - np.minimum(r.integers(2, 15, n), np.floor(hold * .58))
    duration = np.minimum(r.integers(1, 11, n), hold - switch)
    alt = -r.uniform(.46, 1, n)
    # Short and long histories are both represented, including observations
    # before a gesture has begun. No release time is available to the net.
    lead = np.minimum(hold - 1, r.integers(1, 29, n))
    lead[r.random(n) < .18] = 3
    observe = np.maximum(hold - lead, 1)
    raw = np.zeros(n)
    path = np.zeros((n, int(hold.max()) + FORECAST + 1), np.float32)
    feedback = np.zeros(n)
    for tick in range(1, path.shape[1]):
        t = np.clip((tick - delay) / ramp, 0, 1) ** curve
        direct = np.where(linear, t, ease(t)) * strength
        blend = np.where(change, ease((tick - switch) / duration), 0)
        feedback = .72 * feedback + r.normal(0, .54, n) * jitter
        value = np.clip(direct + (alt - direct) * blend + feedback * ease(t * 2), -1, 1)
        raw = np.where(tick == hold, value, raw)
        path[:, tick] = path[:, tick-1] + .169 * (np.where(tick <= hold, value, 0.) - path[:, tick-1])
    idx = np.arange(n)
    sign = np.where(path[idx, observe] < 0, -1., 1.)
    def features(t):
        offsets = t[:, None] - np.arange(21, -1, -3)
        active = (offsets > 0) & (offsets <= hold[:, None])
        a = path[idx[:, None], np.maximum(offsets, 0)] * sign[:, None]
        return encode_window(a, ease((t - .96) / 46.56) * active[:, -1], active)
    x = features(observe)
    # A later pose, cropped at release. It is only passed to the EMA encoder.
    future = features(np.minimum(observe + FORECAST, hold))
    y = (raw * sign).astype(np.float32)
    y[np.abs(y) < .10] = 0
    return x, future, y, change, lead


def encode(x, net):
    h = np.tanh(x @ net[0] + net[1])
    z = np.tanh(h @ net[2] + net[3])
    return h, z


def forward(x, net):
    h, z = encode(x, net)
    future = np.tanh(z @ net[4] + net[5])
    return h, z, future, future @ net[6] + net[7]


def train(data, seed=FIRST_SEED, auxiliary=AUX_WEIGHT, epochs=19):
    x, right, y, _, _ = data
    rng = np.random.default_rng(seed)
    params = []
    for a, b in zip(SHAPES, SHAPES[1:]):
        w = rng.normal(0, np.sqrt(1.3 / (a + b)), (a, b))
        params.extend([w.astype(np.float32), np.zeros(b, np.float32)])
    teacher = [w.copy() for w in params[:4]]
    m = [np.zeros_like(w) for w in params]
    v = [np.zeros_like(w) for w in params]
    steps = 0
    batch = 256
    for epoch in range(epochs):
        order = rng.permutation(len(y))
        lr = .0045 * (.17 + .83 * np.cos(epoch * np.pi / (2 * epochs)) ** 2)
        for k in range(0, len(order), batch):
            sel = order[k:k+batch]
            h, z, pred, out = forward(x[sel], params)
            err = out[:, 0] - y[sel]
            # Pseudo-Huber location. A separate stopped residual target estimates
            # the target's conditional absolute error, including abrupt reversals.
            d = np.stack((err / np.sqrt(1 + (err / .21) ** 2),
                          .42 * (out[:, 1] - np.abs(err))), axis=1) / len(sel)
            grads = [None] * len(params)
            grads[6], grads[7] = pred.T @ d, d.sum(axis=0)
            d = d @ params[6].T
            if auxiliary:
                # Predict the representation of a future view. The stopped
                # teacher changes only by EMA, and is discarded at export.
                target = encode(right[sel], teacher)[1]
                d += (pred - target) * (auxiliary / pred.size)
            for i, layer, inp in ((4, pred, z), (2, z, h), (0, h, x[sel])):
                d *= 1 - layer ** 2
                grads[i], grads[i+1] = inp.T @ d, d.sum(axis=0)
                if i:
                    d = d @ params[i].T
            steps += 1
            rate = lr * np.sqrt(1 - .999 ** steps) / (1 - .9 ** steps)
            for i, w in enumerate(params):
                m[i] *= .9
                m[i] += .1 * grads[i]
                v[i] *= .999
                v[i] += .001 * grads[i] ** 2
                w -= rate * m[i] / (np.sqrt(v[i]) + 1e-8)
            if auxiliary:
                for avg, w in zip(teacher, params):
                    avg += .016 * (w - avg)
    return params


def estimate(x, net):
    raw = forward(x, net)[-1]
    # Require some evidence before committing to a direction. The quality
    # factor is a measure of trust, not the probability of winning a point.
    support = ease((np.abs(x[:, 7]) - .017) / .145) * ease((x[:, 10] * 8 - .5) / 2)
    aim = np.clip(raw[:, 0], -1, 1) * support
    trust = np.clip(1 - raw[:, 1], 0, 1) * ease((np.abs(aim) - .025) / .37) * support
    return aim, trust


def measure(data, net):
    x, _, y, change, lead = data
    a, trust = estimate(x, net)
    visible = np.abs(x[:, 7]) > .16
    def row(mask):
        err = np.abs(a[mask] - y[mask])
        active = mask & (np.abs(y) > .35)
        committed = active & (trust >= .55)
        return dict(n=int(mask.sum()), mae=float(err.mean()), strong=int(active.sum()),
                    committed=int(committed.sum()),
                    right=int(((a[committed] * y[committed]) > 0).sum()),
                    mean_trust=float(trust[mask].mean()))
    return {"whole": row(np.ones(len(x), bool)),
            "ordinary_visible": row((~change) & visible), "feint_visible": row(change & visible),
            "last_25ms": row(lead <= 3), "early_100ms_plus": row(lead >= 12),
            "silent": row(x[:, 7] == 0)}


def serialize(net):
    lines = ["extends RefCounted", "## Generated by tools/learn_read.py. Output-major Float32, one bias per output."]
    for i in range(0, len(net), 2):
        w, b = net[i:i+2]
        lines.append(f"static var L{i//2} = PackedFloat32Array([")
        for values in np.column_stack((w.T, b)):
            lines.append("\t" + ", ".join(f"{v:.9g}" for v in values) + ",")
        lines.append("])")
    return "\n".join(lines) + "\n"


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--compare", action="store_true", help="repeat three seeds with and without latent prediction")
    cli.add_argument("--evaluate", action="store_true", help="do not write Godot constants")
    cli.add_argument("--output", type=Path, default=ROOT / "pc/read/weights.gd")
    cli.add_argument("--report", type=Path)
    args = cli.parse_args()
    train_set = population(17027, 512)
    test_set = population(77271, 192)
    summary = {"train_profiles": 512, "test_profiles": 192, "shots_per_profile": 48,
               "future_ticks": FORECAST, "runs": []}
    for seed in range(FIRST_SEED, FIRST_SEED + (3 if args.compare else 1)):
        for weight in ([AUX_WEIGHT, 0.] if args.compare else [AUX_WEIGHT]):
            net = train(train_set, seed, weight)
            if not all(np.isfinite(w).all() for w in net):
                raise RuntimeError("invalid trained weights")
            if not args.evaluate and seed == FIRST_SEED and weight == AUX_WEIGHT:
                args.output.parent.mkdir(parents=True, exist_ok=True)
                tmp = args.output.with_suffix(".tmp")
                tmp.write_text(serialize(net), encoding="utf-8")
                tmp.replace(args.output)
            stats = measure(test_set, net)
            summary["runs"].append({"seed": seed, "auxiliary": weight, "statistics": stats})
            print(seed, weight, sum(w.size for w in net), "parameters",
                  {key: round(v["mae"], 4) for key, v in stats.items()}, flush=True)
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
