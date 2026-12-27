"""Cross-check the two MultiSenseBadminton signals in five anonymous subject folders.

Python 3, curl and NumPy. Uses the same Level 1 annotations and 40 MB per
sensor log as motion_reference.py. Total transfer is about 401 MB. No videos,
surveys, sensor rows, participant scores or per-person summaries are saved.
"""
import argparse
from hashlib import sha256
import json
from pathlib import Path

import numpy as np

import motion_reference as reference

# Pairs of wearable logs in Data Archive Part 1 v1. Each pair shares a subject
# folder. Motion type is determined from Level 1 annotations, not file order.
PAIRS = ((0, 1), (2, 3), (4, 5), (11, 12), (15, 16))
# Central directory CRC, row count, global-position byte offset, SHA-256 of
# the independently recovered numeric suffix returned by reference.tail().
LAYOUT = {
    0: (1475635022, 109129, 184664298, "23507f891a302efc2c60200823c52fa4dc668f0d00d7b0a681d0b7090b07b3ab"),
    1: (1118873360, 109974, 188874326, "798fe3afdbd59f50afa4778089ec5793a701e7b94cca2ff49d11201bd7c98185"),
    2: (215673398, 112498, 195299872, "c86a5153a3901046917c2ab6bda31ef6d50c8b596c885f82b7614319fd5fa048"),
    3: (905385842, 80449, 132453346, "0dcafaedf9141166e155fb16cdc7b8a9f70a0074315e457bae3bd60cf270a06b"),
    4: (3586200662, 107807, 182108110, "332b0c8f806ff13e64f481b2da2c0d6a337f4866b293c43dbe5f6fada3e86633"),
    5: (596204126, 93029, 157727968, "c7a1256f53b1d4d675435a59aa4f01ee985f9750ebcae7838b3e3bd2cd583e5e"),
    11: (377643698, 98903, 155744488, "50e91dc06159704c0b327098d733863d9ac608703a60808bbf688cda8f7afb33"),
    12: (21320825, 102300, 166050032, "2666fcb3647c272ce170e03a9cf8e958ca14dcbaa4e94a6404d054a55a1b38f6"),
    15: (2136590363, 109260, 164831524, "5eaf32ca27344fd44b8235b76bbe204bf38569eac43b14b812be5aeac265dbe2"),
    16: (255975811, 80183, 121370594, "fe4cc94083680fd013d3569679e5ae956c0d9e51782f3966e05162c57137108f"),
}


def select(data, t, intervals, collect=None):
    # Apply the same elbow-extension gate as the single-participant reference.
    events = [(a, b, k) for a, b, k in intervals if t[0] <= a < b <= t[-1]]
    if len({k for _, _, k in events}) != 1:
        raise ValueError("Expected one Level 1 label in each log")
    x, speed, peaks = reference.candidates(data, t)
    arm, forearm = x[:, 5] - x[:, 4], x[:, 6] - x[:, 5]

    def unit(v):
        return v / np.linalg.norm(v, axis=1, keepdims=True)

    elbow = np.degrees(np.arccos(np.clip((unit(-arm) * unit(forearm)).sum(1), -1, 1)))
    velocity = np.zeros(len(speed))
    velocity[2:-2] = (2 * elbow[4:] + elbow[3:-1] - elbow[1:-3] - 2 * elbow[:-4]) * 6
    chosen = []
    for a, b, _ in events:
        subset = [j for j in peaks if a <= t[0] + j / 60 <= b]
        if not subset:
            continue
        best = max(subset, key=lambda j: speed[j])
        j = best - 23 + np.argmax(velocity[best - 23:best + 7])
        if j < 26 or velocity[j] <= 180 or elbow[j + 6] - elbow[j - 6] <= 28:
            continue
        center = t[0] + j / 60
        if not a <= center - .2 < center + .2 <= b:
            continue
        left, right = np.searchsorted(t, [center - .2, center + .2])
        if np.max(np.diff(t[left - 1:right + 1])) <= .04:
            chosen.append(j)
    if not chosen or len(chosen) != len(set(chosen)):
        raise ValueError("Empty or duplicated sample")
    metrics = reference.metrics(x, speed, np.array(chosen))
    if not np.isfinite(metrics).all():
        raise ValueError("Non-finite observations")
    if collect is not None:
        collect(reference.STROKES[events[0][2]], data, t, np.asarray(chosen))
    return {"label": reference.STROKES[events[0][2]], "events": len(events),
            "included": len(chosen), "medians": np.median(metrics, axis=0).round(3)}


def read_log(archive, entry, index, intervals, collect=None):
    crc, n, offset, digest = LAYOUT[index]
    if entry.CRC != crc:
        raise ValueError(f"Unexpected log at index {index}")
    raw = reference.tail(archive, entry)
    if sha256(raw).hexdigest() != digest:
        raise ValueError(f"Unexpected sensor suffix at index {index}")
    start = entry.file_size - len(raw)
    first = (start - offset + 251) // 252
    if not 0 < first < n:
        raise ValueError("Unexpected position stream bounds")
    data = np.frombuffer(raw, "<f4", (n - first) * 63, offset + first * 252 - start).reshape(-1, 21, 3)
    t = np.frombuffer(raw, "<f8", n, offset + 252 * n - start)[first:]
    if not np.all(np.diff(t) > 0) or not np.isfinite(data).all():
        raise ValueError("Invalid positions or timestamps")
    reference.check_axes(data)
    lengths = np.linalg.norm(np.diff(data[:, 14:17], axis=1), axis=2)
    if not np.all((lengths > 17) & (lengths < 49)):
        raise ValueError("Unexpected arm lengths")
    return select(data, t, intervals, collect)


def summarize(logs):
    meta = reference.profile()
    sources = meta["sources"].copy()
    sources["generator"] = "tools/motion_cohort.py"
    result = {
        "schema_version": 1, "sources": sources, "participants": len(PAIRS),
        "times_ms": reference.TIMES_MS, "alignment": meta["alignment"],
        "statistics": "동작별 개인 중앙값을 소수 셋째 자리까지 반올림하고 참가자별 같은 비중으로 다시 중앙값을 계산했다. clear_greater는 같은 사람의 클리어 값이 더 큰 인원수다. 지표와 좌표 정의는 motion-profile.json을 따른다.",
        "limits": "파일 끝부분에서 필터를 통과한 반복 동작만 비교했다. 두 동작은 그립과 타점 높이가 함께 다르다. 0ms는 라켓과 콕의 충돌 시각으로 해석할 수 없다.",
        "counts": {}, "metrics": {},
    }
    for a, b in PAIRS:
        if {logs[a]["label"], logs[b]["label"]} != set(reference.STROKES.values()):
            raise ValueError("Expected one of each stroke per participant")
    matrices = {}
    for kind in reference.STROKES.values():
        group = [logs[i] for pair in PAIRS for i in pair if logs[i]["label"] == kind]
        result["counts"][kind] = {k: sum(log[k] for log in group) for k in ("events", "included")}
        matrices[kind] = np.array([log["medians"] for log in group])
    clear, drive = matrices["forehand_clear"], matrices["backhand_drive"]
    for i, (key, (unit, _)) in enumerate(reference.METRICS.items()):
        result["metrics"][key] = {
            "unit": unit,
            "forehand_clear": np.median(clear[:, :, i], axis=0).tolist(),
            "backhand_drive": np.median(drive[:, :, i], axis=0).tolist(),
            "clear_greater": (clear[:, :, i] > drive[:, :, i]).sum(axis=0).tolist(),
        }
    return result


def profile():
    archive = reference.archive(25383010)
    if archive["id"] != 44975182:
        raise ValueError("Expected Data Archive Part 1 v1")
    entries, intervals = reference.entries(archive), reference.annotations()
    folders = [entries[i].filename.rsplit("/", 1)[0] for pair in PAIRS for i in pair]
    if folders[::2] != folders[1::2] or len(set(folders)) != len(PAIRS):
        raise ValueError("Unexpected subject grouping")
    return summarize({i: read_log(archive, entries[i], i, intervals) for pair in PAIRS for i in pair})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    result = json.dumps(profile(), ensure_ascii=False, indent=2, allow_nan=False)
    args.out.write_text(result + "\n", encoding="utf-8")
