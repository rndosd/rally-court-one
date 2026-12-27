# 재생성 도구

플레이와 일반적인 코드 수정에는 이 단계를 건너뛰어도 됩니다. 실행에 필요한 리소스가 이미 `pc/`에 들어 있습니다. 아래 명령은 모두 저장소 루트 기준입니다. 작업 도중 게임 리소스를 덮어쓰지 않도록 우선 `build/`로 결과를 내보내세요.

## 선수와 라켓

Godot 4.7.2 표준판을 사용합니다. 임시 프로젝트에서 모델을 임포트하면 일곱 가지 타법을 담은 모션과 유니폼 리소스를 생성할 수 있습니다. 아래는 Bash 명령입니다.

```sh
mkdir -p build/actor/athlete
cp tools/actor/* build/actor/
printf 'config_version=5\n[application]\nconfig/name="Court Bake"\n' > build/actor/project.godot
godot --headless --path build/actor --import
godot --headless --path build/actor -s "$PWD/tools/athlete_bake.gd"
godot --headless --path build/actor -s "$PWD/tools/athlete_jersey.gd"
```

결과는 `build/actor/athlete/`에 있습니다. 바꾼 리소스를 `pc/athlete/`에 복사한 뒤 `godot --headless --path pc -s ../tests/athlete.gd -- --deep`으로 타점과 관절을 확인하세요.

라켓과 손은 NumPy를 사용합니다. 아래 두 번째 명령은 **현재 프로젝트의 라켓 리소스를 갱신합니다**. 변경 중인 작업은 먼저 보관하세요.

```sh
python3 tools/gear_bake.py build/gear/parts.dat
godot --headless --path pc -s ../tools/gear_pack.gd -- "$PWD/build/gear/parts.dat"
```

## 효과음과 경기 영상

효과음은 NumPy, SciPy와 FFmpeg를 사용합니다. `python3 tools/sound_build.py --output build/foley`로 원본 녹음 없이 효과음 19개와 공원 배경음을 생성합니다. `--output`을 생략하면 `pc/foley/` 파일을 갱신합니다.

아래 명령은 그래픽 환경에서 단식과 복식 경기 장면을 렌더링한 뒤 타구음과 발소리를 합칩니다. NumPy와 libx264, AAC를 지원하는 FFmpeg 및 ffprobe가 필요합니다. 출력 경로는 새 폴더를 사용하세요.

```sh
godot --path pc --resolution 1280x720 --fixed-fps 60 --audio-driver Dummy -s ../tools/film.gd -- "$PWD/build/match" --studio --direct clip=0,444,637,46,1,-1,1 clip=1,276,869,46,1,-1,1
python3 tools/encode_film.py build/match build/match.mp4
```

## 읽기와 모션 참고 자료

- [상대의 준비 동작 예측기](read_model.md)는 합성 입력으로 평가할 수 있습니다. `learn_read.py`를 실행할 때 `--evaluate`를 생략하면 가중치를 다시 씁니다.
- `motion_take.py`는 NumPy와 curl을 사용해 공개 센서 자료의 일부를 내려받아 두 가지 타법의 자세를 생성합니다. 출력 위치를 지정하세요. 예를 들어 `python3 tools/motion_take.py build/takes.gd build/takes.json`으로 비교용 파일을 만들 수 있습니다.
- `smash_reference.py`는 NumPy와 Pillow로 논문 그림의 평균선을 읽습니다. `--input-dir`로 오프라인 그림 폴더를 지정하지 않으면 원본 그림을 요청합니다.
- `shade.py`는 NumPy, SciPy, Pillow로 코트 그늘을 합성해 `pc/park/shade.png`를 갱신합니다.

[출처 및 라이선스](../THIRD_PARTY.md) · [웹 빌드](../README.md#모바일-웹-빌드) · [테스트](../CONTRIBUTING.md)
