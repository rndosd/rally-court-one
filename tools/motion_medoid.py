"""Select one real, complete full-body swing as the representative motion."""
import numpy as np

VELOCITY_WEIGHT = 4.0  # weight of the per-frame direction-change term
TIE_TOLERANCE = 1e-12  # absolute; costs are bounded because bones are unit vectors


def representative(points: np.ndarray, groups: np.ndarray, edges: np.ndarray) -> int:
    """Return the index of the group-balanced medoid swing.

    points: (N, T, J, 3) aligned repetitions; groups: (N,) integer labels;
    edges: (E, 2) integer (parent, child) joint indices.

    Unit bone directions u = (child - parent) / |child - parent| remove the
    origin and body proportions. With v[t] = u[t+1] - u[t], the distance is
        D(i, j) = mean_{t,e} |u_i - u_j|^2 + 4 * mean_{t,e} |v_i - v_j|^2.
    Each of G groups has equal total weight: w_j = 1 / (G * size(group_j)).
    D is squared Euclidean in a joint feature space x, and sum_j w_j = 1, so
        sum_j w_j |x_i - x_j|^2 = |x_i - m|^2 + constant, m = sum_j w_j x_j.
    The exact medoid is thus the real swing nearest to the weighted mean m,
    found in O(N*T*E) without an N x N matrix. Ties return the first index.
    Raises ValueError for invalid shapes, types, indices, values or bones.
    """
    points, groups, edges = map(np.asarray, (points, groups, edges))
    if points.ndim != 4 or points.shape[3] != 3 or points.dtype.kind not in "iuf":
        raise ValueError("points must be a real array of shape (N, T, J, 3)")
    n, frames, joints, _ = points.shape
    if n < 1 or frames < 2 or joints < 2:
        raise ValueError("points requires N >= 1, T >= 2 and J >= 2")
    if groups.shape != (n,) or groups.dtype.kind not in "iu":
        raise ValueError("groups must be an integer array of shape (N,)")
    if edges.ndim != 2 or edges.shape[1] != 2 or edges.dtype.kind not in "iu":
        raise ValueError("edges must be an integer array of shape (E, 2)")
    if len(edges) == 0 or edges.min() < 0 or edges.max() >= joints:
        raise ValueError("edges must be non-empty with indices in [0, J)")
    points = points.astype(np.float64)
    if not np.isfinite(points).all():
        raise ValueError("points must contain only finite values")

    # Rescale by the largest component first so that squaring is safe.
    bones = points[:, :, edges[:, 1]] - points[:, :, edges[:, 0]]
    scale = np.abs(bones).max(axis=-1, keepdims=True)
    if not np.isfinite(scale).all() or (scale == 0).any():
        raise ValueError("every bone must have finite, non-zero length")
    bones /= scale
    units = bones / np.linalg.norm(bones, axis=-1, keepdims=True)

    # Every group contributes the same total weight to the mean motion.
    _, inverse, counts = np.unique(groups, return_inverse=True, return_counts=True)
    weights = 1.0 / (counts.size * counts[inverse])
    residual = units - np.tensordot(weights, units, axes=(0, 0))

    # Differencing is linear, so residual differences are velocity residuals.
    pose = np.square(residual).sum(axis=-1).mean(axis=(1, 2))
    velocity = np.square(np.diff(residual, axis=1)).sum(axis=-1).mean(axis=(1, 2))
    cost = pose + VELOCITY_WEIGHT * velocity
    return int(np.flatnonzero(cost <= cost.min() + TIE_TOLERANCE)[0])
