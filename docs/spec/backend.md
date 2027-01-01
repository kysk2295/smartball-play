# SmartBall Play 백엔드 설계 v3 (2026-11-09)

> v3: **로그인 없음, 닉네임만.** 보호자 계정·동의·보호자 잠금은 빼기로 했다(2026-11-09 사용자 결정). v2를 대체한다. 앱 화면: [SmartBall Play 앱 화면](https://claude.ai/artifact/8LinfqEGarsidaeo48ywLM) · 명세: [README.md](README.md)
> 이 문서는 **제품 전체** 백엔드다. 시연(4주) 범위는 §11에서 자른다.

## 1. 화면에서 뽑은 기능

| 화면 | 백엔드가 해야 할 일 |
|---|---|
| 01~03 홈·듣기·생각 | 아이 말 → 규칙 만들기(AI), AI 사용량 제한 |
| 04 게임 소개 | 말로 고치기(AI), 바뀐 항목 비교, **내 게임에 저장** |
| 05~07 센서 게임·결과 | 한 판 결과 저장, **프로필별** 최고 기록·새 기록 판정 |
| 08~11 AR 매트 게임 | 매트 정의 내려주기, 실시간 매트 추적, 사진 판정 (사진은 저장 안 함) |
| 12 게임 탭 | 기본 게임 목록(앱 업데이트 없이 추가 가능), 내 게임, 즐겨찾기 |
| 13 기록 탭 | 오늘 기록, 닉네임별 최고 기록, 최근 게임, 닉네임끼리 순위 |
| 14 공 탭 | 이 폰에 등록된 공(이름·펌웨어·마지막 배터리), 매트 PDF, 서버 상태, 닉네임 관리 |
| 15 처음 연결 | 공 등록 |
| **새로 필요한 화면** | 처음 실행 때 닉네임 정하기, 게임 시작 때 "누가 놀아?" 닉네임 고르기 |

## 2. 구조

```mermaid
flowchart LR
  App["iPhone 앱 (Flutter)\n기기 ID + 닉네임"] -- "HTTP /v1\nX-Device-Id" --> API["게임 API (FastAPI)\n규칙 · AI · 비전 · 기록"]
  API --> DB[("SQLite (로컬 모드)\n또는 Postgres (클라우드)")]
  API --> Claude["Claude API"]
  API --> CV["OpenCV\n(같은 프로세스)"]
  Ball["스마트볼"] -- "BLE" --> App
```

- **로그인 없음.** 앱을 처음 열 때 무작위 **기기 ID**(UUID)를 만들어 폰에 저장하고, 모든 요청에 `X-Device-Id` 헤더로 보낸다. 서버는 이 ID로 그 폰의 닉네임·내 게임·기록을 묶는다.
- **게임 API는 지금 `server/`의 FastAPI 하나.** 시연은 **로컬 모드**(Mac, SQLite). 같은 코드를 나중에 클라우드(Postgres)에 올릴 수 있게 저장소 계층만 갈아 끼운다.
- 비전(OpenCV)은 API 서버 안에서 돈다. 사진·프레임은 메모리에서만 쓰고 저장하지 않는다.

## 3. 닉네임

- 처음 실행 때 "이름을 정해 줘" → 닉네임(최대 10자)과 색을 정한다. 한 폰에 닉네임 여러 개(최대 6) — 형제·친구가 같이 쓰는 경우.
- 게임을 시작할 때 "누가 놀아?"에서 닉네임을 고른다 (2인 게임이면 두 명). 기록은 닉네임에 쌓인다.
- 닉네임은 앱 안에서 바로 바꾸고 지울 수 있다. 별도 잠금 화면은 없다.
- 폰을 바꾸면 기록은 따라가지 않는다(기기 ID 기준). 필요해지면 나중에 "기록 옮기기 코드"를 더한다.
- 받는 정보는 닉네임과 색뿐이다. 실명·나이·사진은 받지 않는다.

## 4. 데이터 모델

```mermaid
erDiagram
  DEVICE_OWNER ||--o{ PROFILE : "닉네임"
  DEVICE_OWNER ||--o{ BALL : "공"
  DEVICE_OWNER ||--o{ MY_GAME : "내 게임"
  DEVICE_OWNER ||--o{ SESSION : "한 판"
  SESSION ||--o{ SESSION_PLAYER : "참가"
  PROFILE ||--o{ SESSION_PLAYER : ""
  PROFILE ||--o{ BEST : "최고 기록"
  DEVICE_OWNER ||--o{ AI_REQUEST : "AI 사용"
```

| 테이블 | 주요 열 | 메모 |
|---|---|---|
| `owner` | device_id(앱이 만든 UUID), created_at, last_seen_at, ai_quota_day | 폰 하나. 첫 요청 때 자동 생성 |
| `profile` | id, device_id, nickname, color, created_at, deleted_at | 닉네임. 폰당 최대 6 |
| `ball` | id, device_id, ble_name, chip_id, nickname, fw_version, last_battery, last_seen_at | 공. `(device_id, chip_id)`가 같으면 같은 공 |
| `catalog_game` | id(rule id), rule_json, version, sort, published, min_app_version | 기본 게임. 서버에서 추가·수정 |
| `my_game` | id, device_id, rule_json, rule_hash, title, game_type, request_text, source(ai·edit), favorite, created_by_profile, created_at, deleted_at | 내 게임. 같은 `rule_hash`는 하나로 |
| `session` | id(앱이 만든 UUID), device_id, game_ref(catalog:id · mine:id), title, game_type, mode, rounds, started_at, ended_at, ball_ids, app_version | 한 판. id를 앱이 만들어 재전송해도 중복 안 됨 |
| `session_player` | session_id, slot, profile_id(없으면 null + name), score, result(WIN·LOSE·DRAW·NONE), metric_key, metric_value, metric_unit, higher_is_better | 사람별 결과 |
| `best` | profile_id, game_type, metric_key, value, unit, higher_is_better, session_id, at | 닉네임별 최고 기록 |
| `ai_request` | id, device_id, profile_id, kind(generate·edit·chat), request_text(chat은 비워 둔다), result_game_type, source, tokens_in, tokens_out, ms, created_at | AI 사용량. request_text는 30일 뒤 지움 |

- 모든 데이터는 `device_id`로 나뉜다. API는 헤더의 기기 것만 읽고 쓴다.
- 시간은 UTC 저장, "오늘"은 Asia/Seoul 기준.

## 5. API (`/v1`, JSON)

모든 요청에 `X-Device-Id: <UUID>` (없으면 400 `NO_DEVICE_ID`). 오류: `{"ok": false, "error": "<코드>", "hint": "<한국어>"}`.

### 5-1. 시작

| 경로 | 내용 |
|---|---|
| `GET /v1/me` | 이 기기의 닉네임·공·남은 AI 횟수 한 번에 (앱 시작 때 1회). 처음 보는 기기면 만들고 빈 목록 |
| `GET /v1/app-config` | 최소 앱 버전, 기능 켜기·끄기(예: AR), 공지 |
| `GET /v1/health` | 서버·DB·AI·비전 상태 |

### 5-2. 닉네임

| 경로 | 내용 |
|---|---|
| `GET /v1/profiles` | 목록 |
| `POST /v1/profiles` | `{nickname, color}` (같은 기기에 같은 닉네임 금지) |
| `PATCH /v1/profiles/<id>` | 닉네임·색 바꾸기 |
| `DELETE /v1/profiles/<id>` | 기록 포함 지우기 |

### 5-3. 공

| 경로 | 내용 |
|---|---|
| `GET /v1/balls` | 등록된 공 |
| `PUT /v1/balls/<chip_id>` | 등록·갱신 (BLE 이름, 별명, 펌웨어, 마지막 배터리). 연결될 때마다 앱이 보냄 |
| `DELETE /v1/balls/<id>` | |

### 5-4. 게임

| 경로 | 내용 |
|---|---|
| `GET /v1/catalog` | 기본 게임 (ETag로 캐시). 지금은 10개 |
| `GET /v1/games` | 내 게임 (즐겨찾기 먼저, 최근 순) |
| `POST /v1/games` | 저장 `{rule, request_text?, source, profile_id?}` → 같은 규칙이면 기존 id |
| `PATCH /v1/games/<id>` | 제목 바꾸기, 즐겨찾기 |
| `DELETE /v1/games/<id>` | |

### 5-5. AI

| 경로 | 내용 |
|---|---|
| `POST /v1/rules/generate` | `{request, players, balls, has_camera, profile_ids}` → `{rule, explain, source, quota_left}` |
| `POST /v1/rules/edit` | `{rule, request, has_camera}` → `{rule, explain, changes:[{field, from, to}], source, quota_left}` |
| `POST /v1/rules/validate` | 스키마 + 의미 검사 |
| `POST /v1/chat` | 공이랑 이야기. `{lines:[{who: child·ball, text}], battery?, charging?}` → `{reply, light, keep_light, buzz, action, game_request, source, chat_left}` |

- **사용량 제한**: 기기당 하루 50번(설정값). 넘으면 오프라인 대체 규칙으로 답하고 `quota_left: 0`.
- **이야기(`/v1/chat`)는 따로 센다**: 기기당 하루 100번(`SMARTBALL_CHAT_DAILY_LIMIT`). 게임 만들기 횟수를 쓰지 않는다. 서버 전체 한도에는 함께 들어간다.
  - 주고받은 말은 앱이 들고 있다가 매번 보낸다. 서버는 **저장하지도, 기록(로그)에 남기지도 않는다.** 마지막 줄이 아이 말이 아니면 400 `NO_CHILD_LINE`.
  - `light`: red·orange·yellow·green·blue·purple·pink·white·rainbow·off. `keep_light`면 아이가 부탁한 빛이라 말이 끝나도 그대로 둔다. `buzz`면 한 번 떤다.
  - `action`: none · make_game(`game_request`로 게임 만들기를 시작) · end(이야기 끝).
- 위험한 요청(사람을 향해 던지기 등)은 가장 가까운 안전한 게임으로 바꾸고 설명 (v1과 같음).
- AI에는 **말한 글자와 인원·공 수만** 보낸다. 닉네임은 보내지 않는다.

### 5-6. 비전

| 경로 | 내용 |
|---|---|
| `GET /v1/mats`, `GET /v1/mats/<id>.json`, `GET /v1/mats/<id>.pdf` | 매트 |
| `POST /v1/vision/track` | 명세 §3-3b. 초당 3~5장, 기기당 동시 1 스트림 |
| `POST /v1/vision/judge` | 명세 §3-3 |

### 5-7. 기록

| 경로 | 내용 |
|---|---|
| `POST /v1/sessions` | 한 판 저장 (아래). 같은 id 재전송은 무시하고 같은 답 |
| `GET /v1/records?profile_id=` | `{today, bests, recent, board}` — 닉네임을 안 주면 이 기기 전체 |
| `GET /v1/sessions?before=&limit=` | 지난 판 목록 (페이지) |

`POST /v1/sessions` 요청:

```json
{ "id": "9f1c…(앱 UUID)", "game_ref": "mine:abc123", "title": "공룡 알 폭탄", "game_type": "BOMB_PASS",
  "mode": "SENSOR", "rounds": 3, "started_at": "…", "ended_at": "…", "ball_ids": ["…"],
  "players": [
    { "slot": 1, "profile_id": "p1", "score": 0, "result": "WIN", "metric": null },
    { "slot": 2, "profile_id": "p2", "score": 3, "result": "LOSE", "metric": null } ] }
```

`metric`은 v1 표와 같다 (SHAKE_COUNT `shakes_in_<t>s`, FREEZE `hold_s`, SPIN_TOP `turns`, EGG_DELIVERY `delivery_s`(낮을수록 좋음), TARGET_ROLL `score`, CURLING `closest_mm`(낮을수록), COLOR_CALL `hits`, BINGO `throws_to_bingo`(낮을수록), GOAL `goals`, BOMB_PASS 없음). 응답: 사람마다 `{slot, new_best, previous_best}`.

`board`: 이번 주 이 폰의 닉네임끼리 게임별 1등 (밖으로 공개 안 함).

## 6. 주요 흐름

### 6-1. 처음 실행
1. 앱이 기기 ID를 만들어 저장 → `GET /v1/app-config`, `GET /v1/catalog`, `GET /v1/me`
2. "이름을 정해 줘" → `POST /v1/profiles`
3. 공 흔들어 연결(15번 화면) → `PUT /v1/balls/<chip_id>`

### 6-2. 말로 게임 만들고 놀기
1. "누가 놀아?" → 닉네임 2개
2. 말하기 → `POST /v1/rules/generate` → 04 화면 → (말로 고치기 `POST /v1/rules/edit`) → 자동 `POST /v1/games`
3. 플레이 (BLE, 서버 호출 없음) → 결과 → `POST /v1/sessions` → 새 기록이면 "새 기록!"

### 6-3. AR 매트 게임
1. `GET /v1/mats/<id>.json` (캐시)
2. 카메라 프레임 → `POST /v1/vision/track` 반복 → 칸 겹쳐 그리기
3. 공 멈춤(STP) → 사진 1장 `POST /v1/vision/judge` → 점수(앱) → 다음 공 … → `POST /v1/sessions`

### 6-4. 인터넷이 끊겼을 때
- 기본 게임·센서 게임은 그대로. 비전·AI는 "로컬 모드" 서버(같은 Wi-Fi의 Mac)가 설정돼 있으면 그쪽으로, 없으면 안내.
- 결과는 기기 안 대기열에 쌓고 연결되면 `POST /v1/sessions`를 순서대로 다시 보낸다 (id가 같아 중복 없음).

## 7. AI 비용·안전

- 모델은 설정값(`SMARTBALL_MODEL`), 짧은 출력·낮은 effort, 구조화 출력. 한 번에 수백 토큰 수준.
- 기기당 하루 한도 + 서버 전체 하루 한도(비용 상한). 넘으면 오프라인 대체.
- `ai_request`에 토큰 수·시간 기록 → 하루 비용 확인.
- 만든 규칙은 항상 스키마·의미 검사를 통과해야 저장·실행.

## 8. 개인정보

| 저장함 | 저장 안 함 |
|---|---|
| 닉네임·색, 게임 기록, 공 정보, AI에 한 말(글자, 30일) | 목소리 녹음, 카메라 사진·프레임, 실명·나이·사진, 위치, 이메일 |

- 음성 인식은 iPhone 안에서 한다. 서버에는 글자만 온다.
- 로그인이 없으니 닉네임·기록 지우기는 앱의 닉네임 화면에서 바로 한다.

## 9. 그 밖의 결정

### 9-2. 기본 게임 업데이트
`catalog_game`을 서버에서 바꾸면 앱이 ETag로 새로 받는다. 새 game_type은 `min_app_version`보다 낮은 앱에는 안 보인다.

### 9-3. 나중에 (지금 안 함)
다른 폰과 게임 공유(공유 코드), 폰 바꿀 때 기록 옮기기 코드, 공개 게임 모음(검토 필요), 웹 관리자 화면.

## 10. 환경

| | 로컬 모드 (시연·개발) | 클라우드 (나중에) |
|---|---|---|
| 실행 | Mac `uvicorn` | Fly.io / Render 같은 곳 (FastAPI 컨테이너) |
| DB | SQLite `server/data/smartball.db` | Postgres |
| 비용 | 0 | 서버 월 몇 달러 + Claude 사용량 |

코드는 하나. 저장소 계층(`repo`)만 SQLite/Postgres로 갈아 끼운다. 마이그레이션은 SQL 파일 순번으로.

## 11. 시연(4주)까지 범위

| 우선 | 무엇 |
|---|---|
| **P0 (시연에 꼭)** | 로컬 모드 전체: 기기 ID, 닉네임, 공 등록, 내 게임, 기록·새 기록, AI 만들기·고치기(완료), 비전 track(완료)·judge(완료). SQLite, `/v1` |
| P1 | 클라우드 배포 |
| P2 | 공유 코드, 기록 옮기기 |
