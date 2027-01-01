# SmartBall Play

**말로 게임을 만들고, 진짜 공으로 노는 스마트볼**

"폭탄 돌리기 하자! 우리 셋이야"라고 말하면 AI가 게임을 준비하고, 공이 빛과 진동과 소리로 함께 놀아 줍니다.
스마트볼은 흔들고, 돌리고, 굴리는 움직임을 스스로 알아채는 지름 100 mm 공입니다. 아이폰 앱과 블루투스로 이어져서, 공 하나로 여러 가지 게임을 할 수 있습니다.

<table>
  <tr>
    <th width="33%" align="center">흔들기</th>
    <th width="33%" align="center">폭탄 돌리기</th>
    <th width="33%" align="center">무지개빛</th>
  </tr>
  <tr>
    <td width="33%" align="center"><img src="docs/readme/shake.webp" width="100%" alt="손으로 공을 흔들 때마다 분홍, 빨강, 노랑, 초록, 하늘색으로 번쩍이는 영상"></td>
    <td width="33%" align="center"><img src="docs/readme/bomb.webp" width="100%" alt="공이 점점 빠르게 깜빡이다가 빨갛게 터지는 영상"></td>
    <td width="33%" align="center"><img src="docs/readme/rainbow.webp" width="100%" alt="충전 받침대 위의 공이 무지개색으로 천천히 바뀌는 영상"></td>
  </tr>
  <tr>
    <td width="33%" align="center">흔들 때마다 색이 바뀌고 진동과 소리가 납니다.</td>
    <td width="33%" align="center">깜빡임이 점점 빨라지다가 빨갛게 터집니다.</td>
    <td width="33%" align="center">받침대에 올려 두면 무선으로 충전합니다.</td>
  </tr>
</table>

<p align="center">
  <a href="docs/readme/demo.webp">영상 이어서 보기 (26초, 소리 없음)</a><br>
  <sub>빛과 반응을 보여 주려고 <a href="tools/ball_show/">촬영용 도구</a>로 공을 움직여 찍었습니다.</sub>
</p>

## 노는 방법

1. **말하기** 앱에 하고 싶은 놀이를 말합니다.
2. **게임 고르기** AI가 사람 수, 시간, 이야기를 맞춰 게임 카드를 만듭니다. 마음에 안 들면 말로 고칩니다.
3. **놀기** 공을 들고 놉니다. 공이 움직임을 알려 주면 앱이 판정하고 점수를 매깁니다.

<p align="center"><img src="docs/readme/app_flow.png" width="100%" alt="앱 화면: 홈, 말하기, 게임 카드, 플레이, 결과"></p>

## 게임 10가지

**공만 있으면 되는 게임**

| 게임 | 규칙 |
|---|---|
| 10초 흔들기 | 10초 안에 공을 다섯 번 흔듭니다. |
| 폭탄 돌리기 | 언제 터질지 모르는 공을 빨리 넘깁니다. 터질 때 들고 있으면 집니다. |
| 얼음 땡 | 음악이 멈추면 공을 든 채 꼼짝하지 않고 버팁니다. 공 2개로 함께 합니다. |
| 팽이 왕 | 공을 팽이처럼 돌립니다. 많이 돌수록 이깁니다. |
| 살금살금 배달 | 공은 달걀입니다. 부딪히지 않게 친구에게 옮깁니다. |

**바닥에 매트를 깔고 폰 카메라로 하는 게임**

| 게임 | 규칙 |
|---|---|
| 타깃 굴리기 | 공을 굴려 가운데 원에 멈추게 합니다. |
| 공 컬링 | 번갈아 굴려서 가운데에 더 가까운 사람이 이깁니다. |
| 색 칸 맞히기 | 앱이 부르는 색 칸에 공을 굴려 넣습니다. |
| 공 빙고 | 칸에 공을 멈춰 내 칸으로 만들고, 한 줄을 먼저 채웁니다. |
| 골대 넣기 | 출발선에서 공을 굴려 골대에 넣습니다. |

AI는 이 열 가지를 바탕으로 시간, 횟수, 이야기를 바꿉니다. 매트는 서버에서 PDF로 받아 A4 여러 장에 인쇄합니다.

## 공 안에 들어 있는 것

<p align="center">
  <img src="docs/readme/exploded.jpg" width="31%" alt="공 안의 부품을 펼친 그림">
  <img src="docs/readme/ball.jpg" width="31%" alt="돌려 닫는 흰색 공">
  <img src="docs/readme/dock_coil.jpg" width="31%" alt="송신 코일이 보이는 충전 받침대">
</p>
<p align="center"><sub>초기 설계의 속 모습 · 완성한 공 · 무선 충전 받침대</sub></p>

| 하는 일 | 부품 |
|---|---|
| 움직임 알아채기, 블루투스 | Seeed XIAO nRF52840 Sense (6축 움직임 센서) |
| 빛 | RGB LED 13개 |
| 진동 | DRV2605L + 10 mm 코인 모터 |
| 소리 | MAX98357A 앰프 + 16 mm 스피커 |
| 전원 | 400 mAh 리튬 폴리머 배터리, Qi 무선 충전 |
| 껍데기와 받침대 | 흰색 PLA로 3D 출력. 위아래 반구를 돌려서 닫습니다 |

## 어떻게 움직이나요

```mermaid
flowchart LR
  ball["공<br/>움직임을 알아챔"]
  app["아이폰 앱<br/>게임 진행 · 점수"]
  server["서버<br/>AI 게임 만들기<br/>사진에서 공 찾기"]
  ball -- "흔들렸어, 멈췄어" --> app
  app -- "초록빛, 짧은 진동" --> ball
  app -- "아이가 한 말, 매트 사진" --> server
  server -- "게임 규칙, 공 위치" --> app
```

공은 움직임만 알려 주고, 게임 규칙은 앱이 압니다. 그래서 공을 그대로 둔 채 앱에서 게임을 바꿀 수 있습니다.
공과 앱이 주고받는 메시지, 게임 규칙 형식은 [명세](docs/spec/README.md)에 모두 적혀 있습니다.

## 직접 해 보기

공이 없어도 앱의 **가상 공**으로 놀아 볼 수 있습니다. 버튼을 누르면 진짜 공처럼 흔들기, 돌리기, 멈춤 신호를 보냅니다.

**앱** (Flutter 3.22, Xcode)

```bash
cd apps/smartball_app
flutter pub get
flutter run
```

**서버** (Python 3.12 이상)

```bash
cd server
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
```

앱 설정에서 서버 주소를 `http://<컴퓨터 IP>:8000`으로 바꿉니다. AI로 게임을 만들려면 서버에 Claude API 키를 넣습니다. 키가 없으면 말 속의 낱말을 보고 기본 게임을 골라 줍니다.

**공까지 만들기**

1. [출력 파일 목록](hardware/README.md)을 보고 껍데기와 받침대를 3D 프린터로 뽑습니다.
2. [펌웨어 안내](firmware/SmartBallPhase4Game/README.md)대로 XIAO 보드에 펌웨어를 올립니다.

리튬 배터리를 쓰니 충전 칩을 거치지 않고 전원을 바로 연결하지 마세요.

## 지금 어디까지 됐나요

공과 앱 연결, 흔들기 감지, 빛, 진동, 소리, 무선 충전은 진짜 공으로 확인했습니다. 카메라로 공 위치를 찾는 기능은 아직 합성 사진으로만 시험했고, 배터리 사용 시간과 떨어뜨렸을 때의 튼튼함도 더 확인해야 합니다. 집에서 만든 시제품이니 아이가 쓸 때는 어른이 함께 있어 주세요.

## 폴더

| 폴더 | 내용 |
|---|---|
| [`apps/smartball_app/`](apps/smartball_app/) | 아이폰 앱 |
| [`firmware/`](firmware/) | 공에 들어가는 펌웨어 (`SmartBallPhase4Game`) |
| [`server/`](server/) | AI 게임 만들기와 카메라 판정 서버 |
| [`hardware/`](hardware/) | 3D 설계, 출력 파일, 부품 목록 |
| [`docs/spec/`](docs/spec/) | 공, 앱, 서버가 함께 지키는 약속 |
| [`tools/`](tools/) | 블루투스 시험과 촬영용 도구 |
