# Credits and licenses

Rally Court One is a first-person badminton game. The original code, documentation,
generated sound effects and project artwork in this repository are distributed under
[GPL-3.0-only](LICENSE). Copyright © 2026 rndosd and contributors.
The following materials keep their own terms. Preserve the notices when redistributing
a build. A copy of the corresponding source should accompany a distributed build or
be available under the conditions of GPL section 6.

## Engine and fonts

* **Godot Engine 4.7.2** is distributed separately. Export templates incorporate
  engine and third-party components. See [Godot and component notices](licenses/godot.txt).
* **Pretendard** by Kil Hyung-jin is under the [SIL OFL 1.1](licenses/pretendard.txt).
  See [Pretendard](https://github.com/orioncactus/pretendard).
* **Barlow Condensed** by Jeremy Tribby and the Barlow Project Authors is under the
  [SIL OFL 1.1](licenses/barlow-condensed.txt). See [Barlow](https://github.com/jpt/barlow).
  Custom font subsets and their derivatives retain the OFL. The web exporter renames
  its trimmed families to Court Text and Court Display.

## Court, athletes and motion

* [Poly Haven](licenses/poly-haven.txt) supplied the Sunny Vondelpark panorama
  by Greg Zaal and Rubberized Track maps by Charlotte Baglioni under CC0 1.0.
  They are scaled and mapped to the sky and court.
* [MakeHuman Community HM08](licenses/hm08-credit.txt) supplied CC0 1.0 body and
  hand geometry. Visible skin was shaped and fitted to the game rig. The model,
  pose tracks and grip meshes are in `tools/actor/` and `tools/gear_*.bin`.
* [MultiSenseBadminton](https://doi.org/10.1038/s41597-024-03144-z) provided
  [sensor positions](https://doi.org/10.6084/m9.figshare.25383010.v1) and
  [annotations](https://doi.org/10.6084/m9.figshare.25383004.v1) under
  [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
  Selected forehand-clear and backhand-drive poses were aligned and converted
  to game coordinates in [takes.gd](pc/athlete/takes.gd).
* Yuvaraj Ramasamy, Yeap Ming Wei, Harley Towler and Mark King (2025),
  [Applied Sciences 15, 844, figures 3–7](https://doi.org/10.3390/app15020844),
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
  Mean jump-smash angle curves were digitized, rounded and retimed in
  [overhead.gd](pc/athlete/overhead.gd). The authors do not endorse this game.

## Sound

[The generator](tools/sound_build.py) creates the impact, racket, shoe, interface
and outdoor sounds with filtered noise and damped oscillators. It uses NumPy,
SciPy and FFmpeg as offline tools. No source recordings are required.
