# SmartBall Play

**아이가 말하면 AI가 게임을 만들고, 그 게임을 진짜 공으로 노는 스마트볼**

지름 100 mm 공 안에 센서, 빛, 진동, 소리, 무선 충전을 넣고, 아이폰 앱과 AI 서버까지 이어 만든 시제품입니다.
회로와 3D 케이스부터 펌웨어, 앱, 서버까지 한 저장소에 있습니다.

<table>
  <tr>
    <th width="33%" align="center">흔들면 바로 답합니다</th>
    <th width="33%" align="center">폭탄이 곧 터집니다</th>
    <th width="33%" align="center">받침대 위에서 쉽니다</th>
  </tr>
  <tr>
    <td width="33%" align="center"><img src="docs/readme/shake.webp" width="100%" alt="손으로 공을 흔들 때마다 분홍, 빨강, 노랑, 초록, 하늘색으로 번쩍이는 영상"></td>
    <td width="33%" align="center"><img src="docs/readme/bomb.webp" width="100%" alt="공이 점점 빠르게 깜빡이다가 빨갛게 터지는 영상"></td>
    <td width="33%" align="center"><img src="docs/readme/rainbow.webp" width="100%" alt="충전 받침대 위의 공이 무지개색으로 천천히 바뀌는 영상"></td>
  </tr>
  <tr>
    <td width="33%" align="center">공 안의 센서가 흔들림을 알아채면 색이 바뀌고 진동과 소리가 납니다.</td>
    <td width="33%" align="center">깜빡임이 점점 빨라지다가 빨갛게 터집니다. 그때 공을 든 사람이 집니다.</td>
    <td width="33%" align="center">공을 올려 두면 무선으로 충전합니다. 선을 꽂을 구멍이 없습니다.</td>
  </tr>
</table>

<p align="center"><a href="docs/readme/demo.webp">승리 장면까지 이어서 크게 보기 (26초, 소리 없음)</a></p>

직접 만든 공을 찍은 영상입니다. 촬영할 때는 앱 대신 맥의 [촬영용 도구](tools/ball_show/)를 썼습니다. 앱이 보내는 것과 같은 블루투스 명령으로 공을 움직입니다.

## 이렇게 놉니다

1. 앱에 대고 말합니다. "폭탄 돌리기 하자! 우리 셋이야"
2. AI가 사람 수, 시간, 이야기를 바꿔 게임 카드를 만듭니다.
3. 공을 들고 놉니다. 공은 빛, 진동, 소리로 답하고, 앱은 판정과 점수를 맡습니다.

<p align="center"><img src="docs/readme/app_flow.png" width="100%" alt="앱 화면: 홈, 말하기, 게임 카드, 플레이, 결과"></p>

| 공의 센서로 하는 게임 | 카메라로 하는 게임 |
|---|---|
| 10초 흔들기 · 폭탄 돌리기 · 얼음 땡 · 팽이 왕 · 살금살금 배달 | 타깃 굴리기 · 공 컬링 · 색 칸 맞히기 · 공 빙고 · 골대 넣기 |

## 구조

```mermaid
flowchart LR
  ball["공<br/>XIAO nRF52840 Sense<br/>펌웨어 C++"]
  app["아이폰 앱<br/>Flutter<br/>게임 진행"]
  server["서버<br/>FastAPI<br/>OpenCV · Claude"]
  ball -- "흔들기 · 돌리기 · 충격 · 던지기" --> app
  app -- "빛 · 진동 · 소리 명령" --> ball
  app -- "말한 내용 · 매트 사진" --> server
  server -- "게임 규칙 · 공 위치" --> app
```

공은 움직임만 알고, 게임 규칙은 앱이 압니다. 그래서 공의 펌웨어를 바꾸지 않고 게임을 늘릴 수 있습니다.

## 풀어야 했던 문제

### AI가 만든 게임이 항상 돌아가게 하기

AI에게 게임을 통째로 만들게 하면 판정할 수 없는 규칙이 나옵니다. 게임 종류 10개를 고정하고, AI는 정해진 JSON 안에서 값과 문구만 바꾸게 했습니다. 서버가 결과를 다시 검사하고, AI를 쓸 수 없을 때는 기본 규칙으로 이어집니다.

### 둥근 공을 무선으로 충전하기

코일끼리는 충전되는데 공에 넣으면 종이 한 장 차이로도 끊겼습니다. 같은 수신기를 평평하게 눕히면 종이 25장을 사이에 두고도 충전됐습니다. 둥근 코일 자리가 문제라고 보고, 공 바닥에 지름 28 mm 평평한 면을 만들어 받침대 위에서 충전되게 했습니다.

<p align="center">
  <img src="docs/readme/dock_off.jpg" width="38%" alt="받침대 위에 놓인 흰색 스마트볼">
  <img src="docs/readme/glow_dock.jpg" width="38%" alt="충전 받침대 위에서 보라색으로 빛나는 스마트볼">
</p>

### 나사 없이 여닫는 공

위아래 반구를 돌려서 닫는 구조로 바꿨습니다. 첫 출력물은 20° 중 몇 도만 돌고 멈춰서, 걸림 높이와 여유를 고친 위 반구를 다시 설계했습니다.

### 공이 켜지다 멈추는 문제

진동 칩이 답하지 않으면 통신 함수가 끝없이 기다려 블루투스가 시작되지 않았습니다. 칩이 답하는지 먼저 확인하고, 답이 없으면 진동만 끄고 켜지게 했습니다.

## 하드웨어

<p align="center">
  <img src="docs/readme/exploded.jpg" width="31%" alt="초기 설계 H0.8 분해 그림">
  <img src="docs/readme/ball.jpg" width="31%" alt="돌려 닫는 흰색 공">
  <img src="docs/readme/dock_coil.jpg" width="31%" alt="송신 코일이 보이는 충전 받침대">
</p>
<p align="center"><sub>초기 설계(H0.8) · 완성한 공 · 무선 충전 받침대</sub></p>

| 역할 | 부품 |
|---|---|
| 두뇌 · 센서 · 블루투스 | Seeed XIAO nRF52840 Sense (6축 IMU) |
| 빛 | 주소 지정 RGB LED 13개 |
| 진동 | DRV2605L + 10 mm 코인 모터 |
| 소리 | MAX98357A + 16 mm 스피커 |
| 전원 | 400 mAh 리튬 폴리머, Qi 무선 충전 |
| 케이스 | CadQuery 코드로 설계, 흰색 PLA 3D 출력 |

## 확인한 것과 남은 것

- [x] 진짜 공으로 확인: 블루투스 연결, 흔들기 감지, 빛, 진동, 소리, 무선 충전
- [x] 앱과 서버 자동 테스트
- [ ] 카메라 인식은 합성 사진으로 시험함. 실제 매트에서 정확도 재기
- [ ] 배터리 사용 시간과 잔량 표시 정확도 재기
- [ ] 던지고 떨어뜨리는 강도 시험

## 폴더

| 폴더 | 내용 |
|---|---|
| [`firmware/`](firmware/) | 공 펌웨어. 지금 쓰는 것은 `SmartBallPhase4Game` |
| [`apps/smartball_app/`](apps/smartball_app/) | 아이폰 앱 (Flutter) |
| [`server/`](server/) | 규칙 만들기와 카메라 판정 서버 (FastAPI) |
| [`hardware/`](hardware/) | CAD 코드, 출력 파일, 부품 목록 |
| [`docs/spec/`](docs/spec/) | 공 · 앱 · 서버가 같이 지키는 통신과 규칙 명세 |
| [`tools/`](tools/) | 블루투스 시험과 촬영용 공 조종 도구 |
