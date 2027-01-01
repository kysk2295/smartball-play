# SmartBall Play 명세 v1 (2026-11-09)

공(펌웨어) · 앱(Flutter, iPhone) · 서버(Python)가 같이 지키는 약속이다. 여기를 고치면 세 쪽을 같이 고친다.

```
[공] XIAO nRF52840 ──BLE──▶ [앱] Flutter (iPhone) ──HTTP(JSON)──▶ [서버] Python FastAPI
  동작 이벤트                  화면·BLE·카메라·음성·게임 엔진         OpenCV 판정 · AI 규칙 생성 · 규칙 검사
  ◀── LED·진동·소리 명령
```

- 펌웨어는 **동작만** 안다(게임 규칙 모름). 게임 진행은 앱이 한다.
- 게임 = **게임 종류(10개 중 하나) + 값(params) + 문구·피드백**인 규칙 JSON. AI도 이 JSON만 만든다. 새 종류·새 동작은 만들 수 없다.
- **2026-11-09 확정:** 기본 게임은 센서 5종 + 비전 5종으로 고정. AI는 블록을 덧붙이지 않고 **값과 문구만 바꾼다**(가장 안전하고 항상 판정 가능).
- 센서로 확정할 수 없는 것(누가 들고 있었나, 받았나)은 자동 판정하지 않고 앱에서 사람이 고른다.

## 1. BLE

| 항목 | 값 |
|---|---|
| 광고 이름 | `SmartBall-A` (두 번째 공은 `SmartBall-B`). 예전 펌웨어는 `SmartBall-V1` |
| 서비스 UUID | `12345678-1234-5678-1234-56789abcdef0` |
| 이벤트 특성 (notify) | `12345678-1234-5678-1234-56789abcdef1` — 공 → 앱 |
| 명령 특성 (write with response) | `12345678-1234-5678-1234-56789abcdef2` — 앱 → 공 |

(UUID는 지금 펌웨어 `SmartBallPhase3BLE`의 바이트 배열을 그대로 읽은 값이다.)

모든 메시지는 **ASCII 한 줄, 쉼표 구분, 20바이트 이하**(기본 MTU에서도 잘리지 않게).

### 1-1. 공 → 앱 (이벤트 특성)

| 메시지 | 뜻 | 값 |
|---|---|---|
| `E,<seq>,SHK,<세기>` | 흔들기 1회 | 세기 0.00~1.00 |
| `E,<seq>,MOV` | 움직이기 시작 | |
| `E,<seq>,STP,<ms>` | 멈춤 확정 | 마지막 움직임 뒤 조용했던 시간 |
| `E,<seq>,SBR,<ms>` | 가만히 버티다 흔들림 (얼음 땡) | 버틴 시간 |
| `E,<seq>,SPN,<rpm>,<바퀴>` | 돌리기 끝 | 최고 rpm, 총 바퀴 수(정수) |
| `E,<seq>,IMP,<g>` | 충격 (1.5g 이상이면 보냄) | 최대 g (소수 1자리). EGG_DELIVERY의 EASY 3g·NORMAL 2g는 앱이 이 값으로 거름 |
| `E,<seq>,THR,<ms>` | 던짐 후보(자유낙하) | 자유낙하 시간 |
| `S,<boot>,<fw>,<batt>,<power>` | 상태 (연결 직후 + 30초마다 + 배터리 부족·충전 상태가 바뀔 때) | boot = 부팅마다 바뀌는 4자리 16진수, fw = 펌웨어 버전(7자 이하), batt = 배터리 % 또는 `-1`(모름), power = `0` 들어오는 5V 없음 / `1` 충전 중 / `2` 5V는 있지만 충전 안 함(다 찼거나 멈춤). 펌웨어 4.1까지는 power 칸이 없다 |
| `A,<id>,OK` / `A,<id>,ERR` | 명령 응답 | |

- `seq`는 부팅 후 1부터 증가(0~65535 순환). 앱은 `(boot, seq)`로 중복을 버린다.
- 앱은 받은 시각(폰 시계)을 따로 기록한다. 공 시각과 폰 시각을 같다고 보지 않는다.

### 1-2. 앱 → 공 (명령 특성)

| 메시지 | 뜻 |
|---|---|
| `C,<id>,LED,<r>,<g>,<b>` | LED 전체 한 색 (0~255). `0,0,0`이면 끄기 |
| `C,<id>,VIB,<ms>` | 진동 (최대 2000ms) |
| `C,<id>,PAT,<이름>` | 정해진 패턴: `OK`(초록 반짝+짧은 진동) `FAIL`(빨강+긴 진동) `TICK`(짧은 진동) `BOOM`(빨강 깜빡+긴 진동) `GO`(흰색 반짝) `CAPTURE`(사진용 고정색, 아래 3-2) |
| `C,<id>,MODE,<GAME|IDLE>` | GAME = 이벤트 감지 켬, IDLE = 절전 쪽 |
| `C,<id>,BEEP,<hz>,<ms>` | 삐 소리 (200~6000 Hz, 최대 2000ms, 펌웨어 4.1부터) |
| `C,<id>,ARM,<이벤트>` | 그 이벤트 감지 다시 시작 (예: 얼음 땡에서 `SBR`, 팽이에서 `SPN`) |

`id`는 **1~99** 순환(가장 긴 명령 `C,99,LED,255,255,255`가 20바이트). 공은 실행하면 `A,<id>,OK`, 모르는 명령이면 `A,<id>,ERR`.

음성은 따로 소리 특성(`12345678-1234-5678-1234-56789abcdef3`, 응답 없는 쓰기)으로 보낸다. 폰이 글을 음성으로 만들어 보내고 공은 틀기만 한다. 묶음 모양: `firmware/SmartBallPhase4Game/SoundStream.h`.

## 2. 규칙 JSON (`smartball.rule/1`)

스키마: [`rule.schema.json`](rule.schema.json). 예시 10개: [`games/`](games/).

```json
{
  "schema": "smartball.rule/1",
  "id": "shake-10s",
  "title": "10초 흔들기",
  "game_type": "SHAKE_COUNT",
  "mode": "SENSOR",
  "players": { "count": 1, "balls": 1, "turns": "ALTERNATE" },
  "rounds": 1,
  "params": { "time_s": 10, "target_count": 5 },
  "texts": { "intro": "10초 안에 공을 다섯 번 흔들어!", "win": "성공!", "lose": "아깝다!" },
  "feedback": { "on_event": "TICK", "on_win": "OK", "on_lose": "FAIL" }
}
```

### 2-1. 게임 종류와 params (값의 범위는 스키마가 강제)

| game_type | mode | 쓰는 이벤트 | params |
|---|---|---|---|
| `SHAKE_COUNT` 흔들기 챌린지 | SENSOR | SHK | `time_s` 5~30, `target_count` 3~30 |
| `BOMB_PASS` 폭탄 돌리기 | SENSOR | MOV (+ 수동: 누가 들고 있었나) | `fuse_min_s` 10~60, `fuse_max_s` 10~60 (≥min), `tick_speedup` true/false |
| `FREEZE` 얼음 땡 | SENSOR | SBR | `play_s` 5~20(음악 시간), `hold_s` 2~10, `hold_step_s` 0~3, `tolerance` EASY/NORMAL/HARD |
| `SPIN_TOP` 팽이 왕 | SENSOR | SPN | `measure` MAX_RPM/TURNS, `attempts` 1~3 |
| `EGG_DELIVERY` 살금살금 배달 | SENSOR | IMP, MOV, STP | `impact_level` EASY/NORMAL/HARD (= 3g/2g/1.5g), `time_limit_s` 10~120, `legs` 1~4 |
| `TARGET_ROLL` 타깃 굴리기 | VISION | STP → 사진 | `mat` = `target_rings`, `points` 3개(안쪽→바깥, 각 0~100) |
| `CURLING` 컬링 | VISION | STP → 사진 | `mat` = `target_rings`, `stones_per_player` 1~4 (공 1개로 번갈아, 매 투구 위치 기록) |
| `COLOR_CALL` 색 칸 맞히기 | VISION | STP → 사진 | `mat` = `color_grid`, `calls` 3~10 (AI/앱이 빨강·노랑·초록·파랑 중 하나를 부름) |
| `BINGO` 빙고 | VISION | STP → 사진 | `mat` = `grid_3x3`, `lines_to_win` 1~3 |
| `GOAL` 골대 넣기 | VISION | STP → 사진 (+ THR 있으면 "던져 넣기") | `mat` = `goal`, `shots` 3~10, `allow_throw` true/false |

- `players.count` 1~4, `players.balls` 1~2, `turns` ALTERNATE(공 1개 번갈아) / SIMULTANEOUS(공 2개 동시, 센서 게임만).
- `rounds` 1~5. `texts`의 각 문구 60자 이하(아이에게 읽어 줌, TTS). `feedback` 값은 1-2의 패턴 이름.
- 점수 계산 방법은 game_type마다 앱/서버 코드에 고정되어 있다. AI는 값과 문구만 바꾼다.

### 2-2. AI 규칙 생성

- 앱 → 서버 `POST /rules/generate` `{ "request": "아이가 한 말", "players": 2, "balls": 1, "has_camera": true }` → `{ "rule": {...}, "explain": "어떻게 바꿨는지 한 줄" }`
- 서버는 LLM에 스키마를 구조화 출력으로 주고, 받은 JSON을 다시 스키마 검사 + 의미 검사(min ≤ max, mode와 game_type 일치, 카메라 없으면 VISION 금지)한다. 실패하면 비슷한 기본 게임으로 바꾸고 이유를 `explain`에 적는다.
- 위험하거나 엉뚱한 요청(사람을 향해 던지기 등)은 가장 가까운 안전한 게임으로 바꾸고 설명한다.
- 서버에 API 키가 없으면 `request` 키워드로 고르는 오프라인 대체 규칙을 돌려준다(시연 안전장치).

## 3. 비전 판정

### 3-1. 매트

- 바닥에 까는 종이 매트. 논리 크기 **800 × 600mm**, A4 용지 여러 장에 나눠 인쇄해 이어 붙임(서버가 PDF 생성, 이음 표시 포함).
- 네 모서리에 **ArUco DICT_4X4_50** 마커 id 0(왼위)·1(오위)·2(오아래)·3(왼아래), 한 변 80mm, 마커 중심이 매트 모서리에서 60mm 안쪽.
- 좌표: 매트 왼위 모서리 (0,0), x 오른쪽, y 아래, 단위 mm.
- 매트 4종 (`server/mats/*.json`에 칸 정의). 서버가 돌려주는 **칸 이름(zone)**:
  - `target_rings`: 중심 (400,300), 반지름 60 / 140 / 240mm 원 3개 → `ring_1`(가운데) · `ring_2` · `ring_3` · `outside`
  - `color_grid`: 2×2 큰 칸 260×260mm → `red` · `yellow` · `green` · `blue` · `gap`(칸 사이·바깥)
  - `grid_3x3`: 180mm 칸 9개 → `cell_1` ~ `cell_9`(왼위부터 가로로) · `outside`
  - `goal`: 골 구역 x 250~550, y 30~180mm, 출발선 y 520 → `goal` · `outside`
  - 모든 매트: 공 중심이 종이 밖이면 `off_mat`
- 매트 색은 옅게(잉크 절약, 공 색과 안 겹치게). 공을 찾는 색(자홍)·청록은 매트에 쓰지 않는다.

### 3-2. 공 찾기

- H0.8 공은 흰색이라 흰 종이 위에서 안 보인다. 그래서 **사진 찍을 때 앱이 `PAT,CAPTURE`를 보내 LED를 고정색으로 켠다**: 공 A = 자홍(255,0,255), 공 B = 청록(0,255,255).
- 서버는 마커 4개로 매트를 위에서 본 모양으로 펴고(호모그래피), 그 위에서 고정색 덩어리를 찾아 중심을 mm로 계산한다.
- 공이 바닥에 닿은 점 ≈ 위에서 본 공 중심(카메라가 비스듬하면 오차 → 사진은 가능한 한 위에서, 기울기 45° 이내 안내).

### 3-3. API

`POST /vision/judge` (multipart): `image` (JPEG), `mat` (매트 id), `ball` (`A`/`B`, 기본 A)

```json
{ "ok": true, "mat": "target_rings",
  "ball": { "x_mm": 412.3, "y_mm": 288.0, "confidence": 0.91 },
  "zone": "ring_1",
  "markers_found": [0,1,2,3],
  "retake": null }
```

실패하면 `"ok": false, "retake": "MARKERS_MISSING" | "BALL_NOT_FOUND" | "BLURRY" | "TWO_BALLS"`와 아이에게 읽어 줄 `"hint"`. 점수는 앱이 zone과 game_type 규칙으로 계산한다(서버는 위치·칸만).

`GET /mats/<id>.pdf` 인쇄용 PDF, `GET /mats/<id>.json` 칸 정의, `GET /health`.

### 3-3b. 실시간 추적 (AR 겹쳐 그리기)

`POST /vision/track` (multipart): `image` (JPEG, 긴 변 640px 이하로 줄여서), `mat`, `ball` (`A`/`B`)

```json
{ "ok": true, "markers_found": [0,1,2,3],
  "H": [[...],[...],[...]],
  "ball": { "x_mm": 412.3, "y_mm": 288.0, "u": 301.5, "v": 422.0, "confidence": 0.8 },
  "ms": 18 }
```

- `H`: 매트 mm 좌표 → **보낸 이미지의 픽셀** 좌표로 가는 3×3 호모그래피(행 우선). 앱은 이걸로 매트 칸(`GET /mats/<id>.json`)을 카메라 화면 위에 그린다.
- 마커가 3개 미만이면 `"ok": false, "H": null`. 공을 못 찾으면 `"ball": null` (실패가 아님).
- 점수 판정은 여전히 `/vision/judge`(원본 해상도 사진 1장)로 한다. `track`은 그리기용이다.
- 앱은 1초에 3~5장 보낸다. 앞 요청이 끝나기 전에는 다음 장을 보내지 않는다.
- 비전 라운드 동안 공 LED는 처음부터 `PAT,CAPTURE`(자홍)로 켜 둔다. 그래야 굴러가는 동안에도 추적된다.

### 3-4. 비전 라운드 순서 (앱)

`READY → (공 MOV) MOVING → (공 STP) STOPPED → 앱이 PAT,CAPTURE + "사진 찍어 줘" → 촬영 → /vision/judge → SCORED 또는 RETAKE`
- 진동은 촬영이 끝날 때까지 보내지 않는다(공이 움직임).
- 한 라운드 점수는 한 번만 확정. 다시 찍으면 이전 결과를 바꾸고 기록을 남긴다.

## 4. 폴더

| 폴더 | 무엇 |
|---|---|
| `docs/spec/` | 이 명세, `rule.schema.json`, `games/*.json` (기본 게임 10개) |
| `firmware/SmartBallPhase4Game/` | 명세 v1 펌웨어 |
| `apps/smartball_app/` | Flutter iPhone 앱 |
| `server/` | Python FastAPI (비전 판정, AI 규칙, 매트 PDF) |
