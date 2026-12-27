# Rally Court One 🏸

휴대폰을 가로로 들고 왼손으로 코트를 누비면서 오른손으로 라켓을 휘두르는 **1인칭 배드민턴 게임**입니다. VR 헤드셋 없이 플레이할 수 있습니다. PC에서는 마우스와 키보드를 씁니다.

[English quick start](#english-quick-start) · [실행 방법](#직접-실행하기) · [조작표](HOW-TO-PLAY.txt) · [아이디어 남기기](https://github.com/rndosd/rally-court-one/issues/new?template=idea.yml)

![단식 경기에서 상대가 점프 스매시를 치는 순간](docs/screenshots/Smash.jpg)

## 첫 랠리

**입문 → 단식 경기**로 시작해 보세요. 상대가 서브를 받아 넘기면 콕이 떨어질 곳과 내가 서야 할 자리가 다릅니다. 왼쪽 화살표를 따라 한 발 먼저 움직여 보세요.

| 왼손으로 자리 잡기 | 오른손으로 받아넘기기 |
| --- | --- |
| ![왼쪽 뒤로 이동하라는 표시](docs/screenshots/Arrow.jpg) | ![백핸드 블록으로 리턴한 모습](docs/screenshots/Return.jpg) |
| 스틱을 화살표 쪽으로 밀고 ‘손 떼기’가 뜨면 놓습니다. | ‘지금 탭’이 뜨면 빛나는 버튼을 한 번 누릅니다. |

- **휴대폰**에서는 오른손 쪽 두 버튼 중 왼쪽이 백핸드, 오른쪽이 포핸드입니다. 몸쪽 콕은 양쪽 그립으로 받을 수 있습니다. 길게 누르고 좌우로 끌면 코스가 바뀝니다. 위로 밀면 띄우기, 가운데는 블록이나 드라이브, 아래는 타점과 힘에 따라 드롭이나 스매시가 됩니다.
- **PC**에서는 WASD로 이동합니다. 마우스 왼쪽은 포핸드, 오른쪽은 백핸드입니다. 누른 채 좌우로 조준하고 위로 밀어 공격하거나 아래로 당겨 짧게 보냅니다. Space로 점프하고 R로 타점을 복기합니다.
- **공을 놓쳤다면** 입문 첫 세 구나 10구 훈련을 해 보세요. 카메라가 빠르게 느껴지면 일시정지 후 설정에서 안정 시점을 켤 수 있습니다.

## 상대의 첫발을 속여 보세요

오른쪽 코스를 몇 번 보여 준 다음 라켓을 놓기 직전에 왼쪽으로 바꿔 보세요. 상대는 화면에 보인 과거 동작을 125ms 늦게 읽습니다. 반복해서 속이면 상대가 첫발을 늦출 수 있습니다. PC에서 **R → O → I**를 차례로 누르면 상대가 움직인 순간과 내 타점을 비교할 수 있습니다.

단식과 CPU 복식, 35타 시범, 훈련과 코스 도전을 지원합니다. 1~99점으로 목표를 정할 수 있습니다. 21점 경기는 20대20부터 두 점 차로 이기며 29대29에서는 다음 한 점으로 끝납니다. 온라인 대전은 지원하지 않습니다.

## 직접 실행하기

[Godot 4.7.2 공식 표준판](https://godotengine.org/download/archive/4.7.2-stable/)에서 **가져오기 → pc/project.godot → F5**를 누르세요. 모델, 모션, 효과음은 들어 있습니다. PC에서 플레이하는 데 Python은 필요 없습니다.

터미널에서는 저장소 루트에서 실행합니다.

```sh
git clone https://github.com/rndosd/rally-court-one.git
cd rally-court-one
godot --headless --path pc --import
godot --path pc
```

### 모바일 웹 빌드

같은 버전의 Godot 내보내기 템플릿과 Python 3.10 이상이 필요합니다. 터미널에서 `godot --version`이 4.7.2로 표시되는지 확인하세요.

```sh
python3 -m pip install fonttools==4.61.1
python3 tools/export_web.py
python3 -m http.server 8000 --bind 127.0.0.1 --directory build/web
```

이 컴퓨터에서 [localhost:8000](http://127.0.0.1:8000/)을 엽니다. 휴대폰에서는 `build/web/`의 내용을 HTTPS 정적 호스트에 올린 뒤 가로로 접속합니다. 전체화면과 방향 잠금은 브라우저에서 허용해야 합니다. 배포 시 [라이선스와 소스 제공 안내](CONTRIBUTING.md#빌드를-배포할-때)를 확인하세요.

## 플레이하면서 궁금한 점

첫 리턴을 놓쳤을 때 어디로 움직여야 할지 알 수 있었나요? 콕이 머리 위를 지날 때 시선이 편했나요? 실제 배드민턴에서 구사하지만 이 게임에서 하기 힘든 샷이 있나요?

[아이디어](https://github.com/rndosd/rally-court-one/issues/new?template=idea.yml)와 [버그 제보](https://github.com/rndosd/rally-court-one/issues/new?template=bug.yml)를 환영합니다. 한국어와 영어 모두 괜찮습니다. 코드로 참여하려면 [기여 안내](CONTRIBUTING.md)를 참고하세요.

## English quick start

A first-person badminton game for desktop and landscape mobile browsers. No VR headset required. Match play is offline against CPU opponents. The in-game text is Korean.

Open `pc/project.godot` in Godot 4.7.2 Standard and press F5. Choose **입문** (beginner) and **단식 경기** (singles). Use WASD to move, hold the left or right mouse button for forehand or backhand and release to swing. On mobile, steer with your left thumb. Tap the highlighted grip when **지금 탭** appears. Feedback in English is welcome.

## 라이선스

프로젝트 고유 코드와 제작물은 [GNU GPL 3.0 전용](LICENSE)으로 제공합니다. 글꼴, 외부 소재, 동작 자료에는 [각각의 이용 조건과 저작자 표시](THIRD_PARTY.md)가 적용됩니다.
