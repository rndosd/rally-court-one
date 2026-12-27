# 함께 만드는 Rally Court One

## 한 장면만 설명해도 충분합니다

코드를 몰라도 [아이디어를 남길 수 있습니다](https://github.com/rndosd/rally-court-one/issues/new?template=idea.yml). 예를 들어 “오른쪽 뒤로 뛰다 콕이 머리 위로 넘어갈 때 발을 멈춰야 할 순간을 모르겠어요”처럼 어떤 공에서 무엇을 하려고 했는지 알려 주세요. 원하는 조작법이나 실제 경기에서 참고할 자세도 환영합니다.

[버그를 제보할 때](https://github.com/rndosd/rally-court-one/issues/new?template=bug.yml)는 기기, 브라우저와 가로 화면 크기, 경기 모드, 난이도, 입력 순서를 적어 주세요. 스크린샷에는 개인정보와 알림이 나오지 않게 해 주세요. 보안과 관련된 비밀값을 공개 이슈에 올리지 마세요.

## 어느 부분을 고칠까요?

| 관심사 | 시작 파일 | 확인할 동작 |
| --- | --- | --- |
| 움직임과 타점 | [round.gd](pc/play/round.gd), [body.gd](pc/play/body.gd) | 같은 그립과 거리에서 정타, 빗맞음, 헛스윙 |
| 공기 저항과 구질 | [flight.gd](pc/play/flight.gd), [shots.gd](pc/play/shots.gd) | 네트 높이와 사이드라인, 낮은 타점 |
| 1인칭 시점 | [view.gd](pc/arena/view.gd), [stroke.gd](pc/arena/stroke.gd) | 급정지, 포핸드와 백핸드, 손과 그립의 연결 |
| 선수 모션 | [motion.gd](pc/athlete/motion.gd), [footwork.gd](pc/play/footwork.gd) | 착지, 런지, 어깨 회전과 실제 임팩트 |
| 상대의 예측과 복기 | [읽기 모델](tools/read_model.md), [defender.gd](pc/read/defender.gd) | 같은 입력에서 읽기 켬·끔 비교, 반복 페인트 |
| 모바일 | [shell.html](pc/web/shell.html), [handset.gd](pc/web/handset.gd) | 양손 입력, 화면 회전 후 재개, 첫 리턴 |

경기 시계는 초당 120틱입니다. 타점 판정과 셔틀 비행은 PC와 웹이 공유합니다. 상대가 타격 전에 보는 준비 동작은 화면에 먼저 드러나야 합니다. 최종 입력이나 미래 낙점을 미리 넘기면 페인트가 통하지 않습니다.

## 변경을 확인하는 방법

Godot 4.7.2와 Python 3.10 이상을 준비하세요. 저장소 루트에서 아래 명령으로 임포트와 빠른 검사를 실행합니다.

```sh
godot --headless --path pc --import
godot --headless --path pc --audio-driver Dummy -- --self-test
godot --headless --path pc -s ../tests/net_approach.gd
```

전체 회귀 검사는 `python3 tools/check.py --deep --jobs 3`으로 실행합니다. 결과는 `build/logs/`에 저장됩니다. 웹은 [내보내기](README.md#모바일-웹-빌드)를 마친 뒤 다음 명령으로 검사할 수 있습니다.

```sh
python3 -m pip install playwright
python3 -m playwright install chromium
python3 tools/check_web.py
```

로컬에 설치된 `chromium`이 있으면 우선 사용합니다. 844×390 가로 터치 환경에서 첫 화면, 서브, 양쪽 그립을 검사하고 `build/screens/`에 캡처를 남깁니다. 실물 기기 측정 결과를 공유할 때는 발열과 터치 지연을 따로 적어 주세요.

## 풀 리퀘스트

1. 포크에서 새 브랜치를 만들고 한 가지 플레이 문제를 다뤄 주세요.
2. 바뀐 동작과 재현 방법을 적고 관련 검사 결과를 첨부해 주세요. 모션과 카메라는 같은 위치의 전후 화면이 도움이 됩니다.
3. 외부 자료를 추가한다면 원본 링크, 저작자, 이용 조건과 변경 내용을 [출처 문서](THIRD_PARTY.md)에 적어 주세요. 배포 권한이 있는 자료만 포함해 주세요.
4. 기여하는 고유 코드는 저장소의 [GPL-3.0-only](LICENSE)를 따릅니다. 생성된 빌드나 개인 설정은 커밋에서 제외해 주세요.

## 빌드를 배포할 때

원본과 수정본 모두 [GPL 3.0](LICENSE)과 [외부 자료 고지](THIRD_PARTY.md)를 확인하세요. 실행 파일 또는 웹 게임을 배포할 때는 해당 버전에 대응하는 전체 소스와 빌드 방법을 GPL 3.0 제6조에 맞게 제공하세요. 예를 들어 웹 배포 페이지에 그 빌드와 일치하는 소스 다운로드 링크를 함께 제공할 수 있습니다. 수정한 경우 변경 내용과 날짜를 표시하세요. 글꼴과 외부 자료의 저작권 고지도 함께 유지하세요.
