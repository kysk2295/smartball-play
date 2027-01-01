# SmartBall Play 서버

앱(iPhone)이 HTTP로 부르는 Python FastAPI 서버다. 새 앱은 `/v1` API(§5)를 쓰고, 닉네임·공·내 게임·기록을 SQLite에 저장한다(로그인 없이 기기 ID로 구분). 하는 일은 아래 세 가지와 그 저장이다.

1. **비전** `POST /vision/judge`: 매트 사진에서 공 위치(mm)와 칸(zone)을 찾는다. 점수는 앱이 계산한다. `POST /vision/track`: AR 겹쳐 그리기용 실시간 추적(매트 호모그래피 + 공 위치).
2. **규칙** `POST /rules/validate`(검사), `POST /rules/generate`(아이 말 → 규칙 JSON), `POST /rules/edit`(말로 고치기). Claude를 쓰고, 키가 없으면 오프라인 규칙.
3. **매트** `GET /mats/<id>.pdf`(A4 여러 장에 1:1로 나눠 인쇄), `GET /mats/<id>.json`(칸 정의).

약속(명세)은 [`docs/spec/README.md`](../docs/spec/README.md)이고, 규칙 스키마와 기본 게임 10개는 `docs/spec/`에서 그대로 읽는다. 서버에 사본이 없으니 명세를 고치면 서버도 바로 따라간다.

## 1. 설치

Python 3.12 이상(이 Mac에서는 `/opt/homebrew/bin/python3.14`로 확인).

```bash
cd server
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
```

`opencv-contrib-python-headless`에 ArUco(`cv2.aruco`)가 들어 있다. 다른 OpenCV 패키지(`opencv-python`)와 같이 깔면 서로 덮어쓰니 하나만 둔다.

## 2. 실행

```bash
cd server
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
```

- `0.0.0.0`이라 같은 Wi-Fi의 iPhone에서 `http://<맥 IP>:8000`으로 접속된다. 맥 IP는 `ipconfig getifaddr en0`.
- 처음 접속하면 macOS가 "들어오는 연결 허용?"을 물을 수 있다. 허용해야 폰에서 닿는다.
- CORS는 시연용으로 모두 열려 있다.
- 확인: `curl http://localhost:8000/health`
- 로컬은 SQLite 파일(`server/data/smartball.db`)에 저장한다. `DATABASE_URL`을 주면 Postgres를 쓴다.

## 3. Claude API 키 (규칙 생성용)

`/rules/generate`와 `/rules/edit`가 Claude를 쓴다. 키가 없어도 서버는 돌아가고, 그때는 낱말로 고르는 **오프라인 규칙**을 돌려준다(시연 안전장치).

둘 중 하나:

```bash
# (가) 환경 변수
export ANTHROPIC_API_KEY=sk-ant-...
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000

# (나) ant CLI 로그인 (SDK가 프로필을 자동으로 읽음)
ant auth login
```

| 환경 변수 | 기본값 | 뜻 |
|---|---|---|
| `SMARTBALL_MODEL` | `claude-opus-5-5` | 규칙 생성·고치기 모델 |
| `SMARTBALL_OFFLINE` | (없음) | `1`이면 키가 있어도 Claude를 부르지 않음 |
| `SMARTBALL_LLM_TIMEOUT` | `40` | Claude 응답 대기 초 |
| `SMARTBALL_BALL_DIAMETER_MM` | `100` | 공 지름(H0.8 = 100mm). 덩어리 크기와 기울기 보정에 씀 |
| `SMARTBALL_SPEC_DIR` | `../docs/spec` | 스키마·기본 게임 폴더 |

Claude 호출 방식: 구조화 출력(`output_config.format` = JSON 스키마), `effort: low`, 서버 쪽 거절 대체(`fallbacks: "default"`, 베타 헤더 `server-side-fallback-2026-07-01`). 받은 JSON은 값 범위를 맞춘 뒤 전체 스키마 + 의미 검사를 다시 하고, 통과 못 하면 기본 게임으로 바꾼다. 거절·네트워크 오류·키 없음이면 오프라인 규칙으로 간다. 응답의 `source`가 `llm` / `fallback` / `offline` 중 무엇인지 알려 준다.

## 4. 매트 인쇄

```bash
cd server
.venv/bin/python -m app.mats_cli          # 4종 모두 → server/mats/out/*.pdf (+ 미리보기 png)
.venv/bin/python -m app.mats_cli goal     # 하나만
```

또는 서버가 켜져 있으면 `http://<맥 IP>:8000/mats/target_rings.pdf`.

- 매트 하나 = 800 × 600mm = **A4 가로 12장**(3열 × 4행).
- 인쇄 설정: **A4 가로, 배율 100%(실제 크기)**. "페이지에 맞춤"을 끄지 않으면 크기가 틀어져 판정이 어긋난다. 각 장 아래쪽의 **50mm 자**를 실제 자로 재서 확인.
- 붙이는 법: 장마다 위쪽에 `page 2/12 row 1/4 col 2/3` 같은 위치가 적혀 있다. 이웃한 장은 겹치는 부분이 있고, 점선이 자를 선이다. 한쪽을 점선대로 자르고 이웃 장 위에 올려 **회색 + 표시가 겹치게** 맞춘 뒤 뒤에서 테이프로 붙인다.
- 네 귀퉁이의 까만 네모(ArUco 마커)는 한 장 안에 온전히 들어가도록 나눴다. 마커는 접히거나 구겨지지 않게 둔다.
- 매트 색은 옅게 했고, 공을 찾는 색(자홍·청록)은 쓰지 않았다.

| 매트 | 칸(zone) |
|---|---|
| `target_rings` | `ring_1`(반지름 60) · `ring_2`(140) · `ring_3`(240) · `outside` |
| `color_grid` | `red` · `yellow` · `green` · `blue` · `gap`(흰 여백) |
| `grid_3x3` | `cell_1` … `cell_9`(왼위부터 가로로) · `outside` |
| `goal` | `goal`(위쪽 가운데 300×150) · `outside` |
| 모든 매트 | 공 중심이 종이 밖이면 `off_mat` |

칸 정의는 `server/mats/*.json`. 좌표는 매트 왼위 (0,0), x 오른쪽, y 아래, mm.

## 5. `/v1` API (앱 v2, 백엔드 설계 v3)

설계는 [`docs/spec/backend.md`](../docs/spec/backend.md)다. **로그인이 없다.** 앱이 처음 열릴 때 만든 무작위 기기 ID(UUID)를 모든 요청의 `X-Device-Id` 헤더로 보내고, 서버는 그 ID로 닉네임·공·내 게임·기록을 묶는다. 다른 기기의 행은 읽지도 바꾸지도 못한다(없는 것처럼 404).

- 헤더가 없으면 400 `NO_DEVICE_ID`, 모양이 틀리면(영문·숫자·`-`·`_` 8~64자) 400 `BAD_DEVICE_ID`. 처음 보는 기기는 첫 요청 때 자동으로 만든다.
- 헤더 없이 되는 것: `GET /v1/health`, `GET /v1/mats`, `GET /v1/mats/<id>.json|.pdf`(브라우저로 PDF를 여는 경우 때문).
- 오류는 항상 `{"ok": false, "error": "<코드>", "hint": "<한국어>"}`. 본문 형식 오류는 422 `INVALID_INPUT`(+`detail`).
- 시간은 UTC로 저장(`2026-11-09T03:04:05.123456Z`), "오늘"·"이번 주(월요일 시작)"는 Asia/Seoul 기준.

### 저장소

- 로컬 모드: SQLite `server/data/smartball.db`(WAL). 서버가 켜질 때 파일을 만들고 `app/migrations/NNN_*.sql`을 순서대로 적용한 뒤(`schema_migrations` 표에 기록), 기본 게임 10개를 `catalog_game`에 넣고(파일 내용이 바뀌면 `version` +1), 30일 지난 AI 요청 글자를 지운다.
- 코드는 `app/repo.py`의 `Repo` 인터페이스만 부른다. SQL은 `SqliteRepo` 안에만 있어서 Postgres 구현을 따로 붙이면 된다. 마이그레이션 SQL도 TEXT id·ISO 시간 문자열·0/1 정수로 써서 Postgres에서 그대로 돈다.

| 환경 변수 | 기본값 | 뜻 |
|---|---|---|
| `SMARTBALL_DB` | `server/data/smartball.db` | SQLite 파일 (테스트는 임시 파일) |
| `SMARTBALL_AI_DAILY_LIMIT` | `50` | 기기당 하루 AI 횟수(만들기+고치기). `owner.ai_quota_day`가 있으면 그 기기만 그 값 |
| `SMARTBALL_CHAT_DAILY_LIMIT` | `100` | 기기당 하루 이야기 횟수(공의 대답 수). 게임 만들기와 따로 센다 |
| `SMARTBALL_AI_SERVER_DAILY_LIMIT` | `2000` | 서버 전체 하루 AI 횟수(비용 상한) |
| `SMARTBALL_MIN_APP_VERSION` | `0.0.0` | `/v1/app-config`의 최소 앱 버전 |
| `SMARTBALL_FEATURE_AR`, `SMARTBALL_FEATURE_AI` | `1` | `0`이면 기능 끄기 신호 |
| `SMARTBALL_NOTICE` | (없음) | 앱 공지 한 줄 |

### 경로

| 경로 | 내용 |
|---|---|
| `GET /v1/me` | 닉네임·공·남은 AI 횟수(`quota_left`, `ai.daily_limit`) |
| `GET /v1/app-config` | 최소 앱 버전, 기능 켜기·끄기, 공지 |
| `GET /v1/health` | 서버·DB·AI·비전 상태 |
| `GET/POST /v1/profiles`, `PATCH/DELETE /v1/profiles/<id>` | 닉네임(1~10자, 기기당 6개, 같은 이름 금지 409 `NICKNAME_TAKEN`, 7번째는 400 `PROFILE_LIMIT`). 지우면 그 닉네임의 최고 기록·판 참가도 지운다 |
| `GET /v1/balls`, `PUT /v1/balls/<chip_id>`, `DELETE /v1/balls/<id>` | 공. 같은 기기+같은 chip_id면 같은 공(보낸 값만 갱신). 새 공이면 201 |
| `GET /v1/catalog` | 기본 게임(`ETag`, `If-None-Match`가 같으면 304). `X-App-Version`이 `min_app_version`보다 낮으면 그 게임은 빠짐 |
| `GET/POST /v1/games`, `PATCH/DELETE /v1/games/<id>` | 내 게임. 규칙 JSON을 키 정렬해 해시 → 같은 규칙이면 기존 id(200, `created:false`), 새로면 201. 목록은 즐겨찾기 먼저·최근 순. PATCH는 `title`(1~30자)·`favorite`. 지우기는 숨김(같은 규칙을 다시 저장하면 같은 id로 살아남) |
| `POST /v1/chat` | 공이랑 이야기. `{lines:[{who, text}], battery?, charging?}` → `{reply, light, keep_light, buzz, action, game_request, source, chat_left}`. 말은 저장하지 않는다 |
| `POST /v1/rules/generate` | `{request, players, balls, has_camera, profile_ids}` → `{rule, explain, source, quota_left}` |
| `POST /v1/rules/edit` | `{rule, request, has_camera, profile_id?}` → `{rule, explain, changes, source, quota_left}` |
| `POST /v1/rules/validate` | 스키마 + 의미 검사 |
| `GET /v1/mats`, `GET /v1/mats/<id>.json`, `.pdf` | 매트 |
| `POST /v1/vision/track`, `POST /v1/vision/judge` | 비전(아래 §6과 같은 응답). track은 기기당 동시 1장, 앞 장이 끝나기 전이면 429 `TRACK_BUSY` |
| `POST /v1/sessions` | 한 판 저장. 같은 `id` 재전송은 저장 안 하고 처음과 같은 답(`duplicate: true`) |
| `GET /v1/sessions?before=&limit=&profile_id=` | 지난 판(최근 순). 다음 쪽은 `before=<next_before>` |
| `GET /v1/records?profile_id=` | `{today, bests, recent, board}` |

**AI 사용량**: 만들기·고치기 한 번이 1회. 하루(서울 기준) 한도를 넘으면 Claude를 부르지 않고 오프라인 규칙으로 답하며 `quota_left: 0`, `quota_exceeded: true`. AI에는 말한 글자와 인원·공 수만 보내고 닉네임은 보내지 않는다. 요청마다 `ai_request`에 글자·결과 게임·`source`·토큰 수·걸린 시간을 남긴다(한도 초과는 `source: quota`, 횟수에 안 셈).

**최고 기록**: 사람마다 `metric: {key, value, unit?, higher_is_better?}`. `higher_is_better`를 안 보내면 `delivery_s`·`closest_mm`·`throws_to_bingo`는 낮을수록, 나머지는 높을수록 좋다. (닉네임, game_type, metric key)마다 하나를 두고, 더 좋으면(같으면 아님) 바꾼다. 첫 기록도 `new_best: true`(`previous_best: null`). 이 기기에 없는 `profile_id`(다른 폰·지운 닉네임)는 손님으로 저장하고 기록은 안 쌓는다. 다른 기기가 이미 쓴 판 `id`면 409 `SESSION_ID_TAKEN`.

**기록 응답**:
- `today`: `{date, games, wins, new_bests, sessions}` (서울 기준 오늘, 판 시간은 `ended_at` → `started_at` → 받은 시각 순)
- `bests`: `[{profile_id, nickname, game_type, metric_key, value, unit, higher_is_better, session_id, at}]`
- `recent`: 최근 10판(`game_ref`로 어떤 규칙인지: `catalog:<id>` / `mine:<id>`)
- `board`: `{week_start, games: [{game_type, by: "metric"|"wins", metric_key, unit, higher_is_better, leader, ranking}]}` — 이번 주 이 폰 닉네임끼리. 기록이 있는 게임은 기록 순, 없는 게임(폭탄 돌리기)은 이긴 횟수 순.

### curl 예시 (처음 실행 → 놀기 → 기록)

```bash
S=http://localhost:8000
D='X-Device-Id: 3f2a9c1e-7b4d-4e8a-9c21-5d6f7a8b9c0d'
J='content-type: application/json'

curl -H "$D" $S/v1/me
# {"ok":true,"device_id":"3f2a…","profiles":[],"balls":[],"ai":{"quota_left":50,"daily_limit":50,"used_today":0},"quota_left":50,…}

curl -H "$D" -H "$J" -X POST $S/v1/profiles -d '{"nickname":"하늘","color":"#FF6B6B"}'
# 201 {"ok":true,"profile":{"id":"c1d0bb52…","nickname":"하늘","color":"#FF6B6B","created_at":"…"}}

curl -H "$D" -H "$J" -X PUT $S/v1/balls/A4:C1:38:9F:22:10 \
  -d '{"ble_name":"SmartBall-A","fw_version":"0.3.1","last_battery":87}'
# 201 {"ok":true,"ball":{"id":"1213…","chip_id":"A4:C1:38:9F:22:10",…},"created":true}

curl -i -H "$D" $S/v1/catalog                       # ETag: "26208a43…"
curl -i -H "$D" -H 'If-None-Match: "26208a43…"' $S/v1/catalog   # 304

curl -H "$D" -H "$J" -X POST $S/v1/rules/generate \
  -d '{"request":"폭탄 돌리기 하자","players":2,"balls":1,"has_camera":true,"profile_ids":["c1d0bb52…"]}'
# {"rule":{…"game_type":"BOMB_PASS"…},"explain":"…","source":"llm","quota_left":49}

curl -H "$D" -H "$J" -X POST $S/v1/games \
  -d '{"rule": <위 rule>, "request_text":"폭탄 돌리기 하자", "source":"ai", "profile_id":"c1d0bb52…"}'
# 201 {"ok":true,"created":true,"game":{"id":"84ab…","ref":"mine:84ab…",…}}   (같은 규칙이면 200, 같은 id)

curl -H "$D" -H "$J" -X POST $S/v1/sessions -d '{
  "id":"9f1c2d3e-0000-4000-8000-000000000002","game_ref":"catalog:shake-10s","title":"10초 흔들기",
  "game_type":"SHAKE_COUNT","mode":"SENSOR","rounds":1,"started_at":"2026-11-09T05:00:00Z","ended_at":"2026-11-09T05:00:12Z",
  "players":[{"slot":1,"profile_id":"c1d0bb52…","score":15,"result":"WIN",
              "metric":{"key":"shakes_in_10s","value":15,"unit":"회"}}]}'
# {"ok":true,"id":"9f1c…","duplicate":false,"players":[{"slot":1,"new_best":true,"previous_best":12}]}

curl -H "$D" $S/v1/records
# {"ok":true,"today":{"date":"2026-11-09","games":4,"wins":4,"new_bests":2,"sessions":[…]},
#  "bests":[{"nickname":"하늘","game_type":"SHAKE_COUNT","metric_key":"shakes_in_10s","value":15,…}],
#  "recent":[…],"board":{"week_start":"2026-11-09","games":[{"game_type":"SHAKE_COUNT","by":"metric","leader":{"nickname":"하늘","value":15},…}]}}

curl -H "$D" "$S/v1/sessions?limit=20"
# {"ok":true,"sessions":[…],"next_before":"2026-11-09T05:00:12.000000Z"}
```

예전 경로(`/health`, `/games`, `/mats/*`, `/vision/*`, `/rules/*`)는 지금 앱을 위해 그대로 둔다. 기기 ID가 필요 없고, AI 사용량 제한·기록 저장도 하지 않는다.

## 6. 예전 경로 API 예시 (`/v1`에도 같은 것이 있음)

### 상태

```bash
curl http://localhost:8000/health
```

### 비전 판정

```bash
curl -F image=@photo.jpg -F mat=target_rings -F ball=A http://localhost:8000/vision/judge
```

```json
{ "ok": true, "mat": "target_rings",
  "ball": { "x_mm": 412.3, "y_mm": 288.0, "confidence": 0.91 },
  "zone": "ring_1", "markers_found": [0,1,2,3], "retake": null, "hint": null }
```

실패하면 `ok: false`, `retake`가 `MARKERS_MISSING` / `BALL_NOT_FOUND` / `BLURRY` / `TWO_BALLS` 중 하나, `hint`는 아이에게 읽어 줄 한국어 한 줄이다(`ball`, `zone`은 `null`). `?debug=true`를 붙이면 선명도, 마커 맞춤 오차, 기울기 보정 전 위치, 추정 카메라 위치, 처리 시간을 함께 준다.

판정 방법:
1. 사진에서 마커 0~3을 찾는다. **3개 이상**이면 진행(한 개가 손발에 가려져도 됨). 2개 이하면 `MARKERS_MISSING`, 사진이 흐리면 `BLURRY`.
2. 마커 모서리로 사진 → 매트(mm) 호모그래피를 구한다.
3. HSV에서 공 색(A 자홍, B 청록)의 진한 테두리 빛을 찾고, 가운데가 하얗게 날아간 부분까지 메워 덩어리 중심을 잡는다. 다른 색 공은 무시한다. 같은 색 덩어리가 둘이면 `TWO_BALLS`.
4. 덩어리 중심은 바닥에서 50mm 떠 있는 공 중심이다. 비스듬히 찍으면 바닥 위치가 카메라 반대쪽으로 밀리므로, 호모그래피에서 카메라 위치를 추정해 바닥 닿는 점으로 되돌린다(45° 기울기에서 약 50mm → 몇 mm).

### 실시간 추적 (AR)

명세 §3-3b. 앱이 카메라 프레임을 **긴 변 640px 이하**로 줄여 1초에 3~5장 보낸다(앞 요청이 끝난 뒤 다음 장).

```bash
curl -F image=@frame.jpg -F mat=target_rings -F ball=A http://localhost:8000/vision/track
```

```json
{ "ok": true, "markers_found": [0,1,2,3],
  "H": [[-0.4199, -0.0486, 454.68], [-0.0342, -0.3903, 334.83], [-0.00026, -0.00015, 1.0]],
  "ball": { "x_mm": 420.3, "y_mm": 280.9, "u": 320.0, "v": 253.4, "confidence": 1.0 },
  "ms": 10 }
```

- `H`: 매트 mm → **보낸 이미지의 픽셀**로 가는 3×3 호모그래피(행 우선, `H[2][2] = 1`). 점 (x, y)mm는 `[u', v', w] = H·[x, y, 1]`, 픽셀은 `(u'/w, v'/w)`. 앱은 이걸로 `GET /mats/<id>.json`의 칸을 화면 위에 그린다. 640px보다 큰 사진이 와도 서버가 640px로 줄여 처리하고, `H`와 `u, v`는 보낸 사진 크기 기준으로 돌려준다.
- `ball.u, v`: 사진 속 공(빛나는 덩어리) 가운데 픽셀. `x_mm, y_mm`: 바닥에 닿은 점(판정과 같은 기울기 보정). 공이 안 보이면 `"ball": null`이고 실패가 아니다.
- 마커가 3개 미만이면 `{"ok": false, "H": null, "error": "MARKERS_MISSING", "hint": "..."}`. 사진을 못 읽으면 `error: "BAD_IMAGE"`.
- `ms`: 서버 처리 시간(JPEG 풀기 포함). 이 Mac에서 합성 640×480 프레임 200장 기준 중앙값 약 3ms, p95 약 8ms(목표 50ms 이내). HTTP 왕복 포함 localhost에서 약 4ms.
- 판정용이 아니다. 흐림 검사·공 두 개 검사가 없고, 가장 큰 덩어리를 공으로 본다. 점수는 여전히 `/vision/judge`(원본 사진 1장)로 한다.
- 잘못된 매트 이름 등은 400 `{"ok": false, "error": "UNKNOWN_MAT", "hint": "..."}`.

### 규칙 검사

```bash
curl -X POST http://localhost:8000/rules/validate \
  -H 'content-type: application/json' --data @../docs/spec/games/goal.json
# 카메라 없는 기기 기준으로 검사
curl -X POST 'http://localhost:8000/rules/validate?has_camera=false' \
  -H 'content-type: application/json' --data @../docs/spec/games/goal.json
```

본문은 규칙 JSON 그대로이거나 `{"rule": {...}, "has_camera": false}`. 응답은 `{"ok", "errors": [{"path","message"}], "warnings"}`. 스키마 외에 fuse_min_s ≤ fuse_max_s, mode와 game_type 일치, VISION이면 공 1개·ALTERNATE, SIMULTANEOUS면 공 2개, 카메라 없으면 VISION 금지를 본다.

### 규칙 생성

```bash
curl -X POST http://localhost:8000/rules/generate -H 'content-type: application/json' \
  -d '{"request": "폭탄 돌리기 더 빨리 터지게 해 줘", "players": 3, "balls": 1, "has_camera": true}'
```

```json
{ "rule": { "schema": "smartball.rule/1", "game_type": "BOMB_PASS", ... },
  "explain": "...", "source": "llm" }
```

오프라인 규칙은 다음 낱말로 고른다(위에서부터 먼저 맞는 것): 폭탄 → 폭탄 돌리기, 컬링, 빙고, 흔들 → 흔들기, 얼음·멈춰·땡 → 얼음 땡, 팽이·돌려 → 팽이 왕, 달걀·배달 → 살금살금 배달, 골대·골 넣·축구 → 골대 넣기, 색·빨강… → 색 칸 맞히기, 굴려·타깃·과녁 → 타깃 굴리기, 아무것도 없으면 10초 흔들기. "20초", "7번", "3판" 같은 숫자는 범위 안에서 반영한다. 사람·동물을 향해 던지거나 때리는 요청은 골대 넣기(던지기 허용)로, 카메라가 없으면 살금살금 배달로 바꾸고 이유를 `explain`에 적는다. 카메라가 없을 때 비전 게임은 비슷한 센서 게임으로 바꾼다(타깃·컬링 → 배달, 색 칸 → 얼음 땡, 빙고 → 흔들기, 골대 → 폭탄 돌리기).

### 말로 고치기

```bash
curl -X POST http://localhost:8000/rules/edit -H 'content-type: application/json' \
  -d '{"rule": '"$(cat ../docs/spec/games/bomb-pass.json)"', "request": "더 무섭게 해 줘, 우리 셋이야", "has_camera": true}'
```

```json
{ "rule": { "id": "bomb-pass", "game_type": "BOMB_PASS", "players": {"count": 3, ...},
            "params": {"fuse_min_s": 10, "fuse_max_s": 26, "tick_speedup": true}, ... },
  "explain": "오프라인 모드(AI 없이): 인원 2→3, 폭탄 최소(초) 15→10, 폭탄 최대(초) 40→26 바꿨어요.",
  "changes": [ {"field": "players.count", "from": 2, "to": 3},
               {"field": "params.fuse_min_s", "from": 15, "to": 10},
               {"field": "params.fuse_max_s", "from": 40, "to": 26} ],
  "source": "offline" }
```

- 본문: `rule`(지금 규칙, 스키마+의미 검사를 통과해야 함), `request`(1~500자), `has_camera`(기본 true).
- AI는 값(params, 인원, 판 수)과 문구(title, texts)만 바꾼다. "폭탄 돌리기로 바꿔", "다른 게임 할래"처럼 다른 게임을 하자는 말일 때만 게임 종류를 새로 고른다. 같은 게임이면 규칙 `id`는 그대로 둔다. 결과는 `/rules/generate`와 같은 방법으로 범위를 맞추고 전체 스키마 + 의미 검사를 다시 한다. 통과 못 하면 낱말 고치기로 간다.
- `changes`는 서버가 앞뒤 규칙을 비교해 만든다(AI가 쓰지 않음). `field`는 점으로 이은 경로(`params.fuse_max_s`), 없던 값·없어진 값은 `null`, 배열(`params.points`)은 통째로 비교한다. 화면 04의 "AI가 바꾼 것" 칩용.
- `source`: `ai`(Claude) / `offline`(키 없음, 거절, 오류, 검사 실패 → 낱말 고치기). `explain` 앞부분이 이유를 알려 준다.
- 오프라인 낱말 고치기:
  - "더 빨리 / 빠르게 / 짧게 / 무섭게 / 긴장" → 시간 값(`time_s`, `play_s`, `time_limit_s`, `fuse_*`)을 약 0.65배, 폭탄은 째깍 빨라지기 켬
  - "더 길게 / 오래 / 천천히" → 시간 값 1.5배
  - "어렵게 / 쉽게" → 흔들기 목표 ±3, 얼음 땡 버티기 ±2초·허용 한 단계, 팽이 기회 ∓1, 배달 충격 감도 한 단계·배달 횟수 ±1·제한 시간, 컬링 굴리기 ∓1, 색 칸 부르기 ±2, 빙고 줄 ±1, 골대 슛 ∓2(어렵게면 던지기 끔), 폭탄은 시간
  - "N명 / 혼자 / 둘 / 셋 / 넷" → 인원, "N판" → 판 수, "N초", "N번" → 시간·횟수(생성과 같은 규칙, 범위 안으로)
  - 게임 낱말 + "바꿔 / 말고 / 대신 / 하자 / 할래" → 그 게임으로, "다른 게임" → 목록의 다음 게임
  - 사람·동물을 향해 던지기 → 골대 넣기(던지기 허용), 카메라 없으면 비전 게임 대신 센서 게임
  - 시간이 바뀌면 제목·문구의 "10초"도 같이 바꾼다. 맞는 낱말이 없으면 그대로 두고 `changes: []`.
- 오류: 고칠 규칙이 틀리면 400 `{"ok": false, "error": "INVALID_RULE", "hint": "...", "errors": [...]}`, 본문 형식이 틀리면 422 `{"ok": false, "error": "INVALID_INPUT", "hint": "...", "detail": [...]}`.

### 오류 모양

새 엔드포인트의 오류는 `{"ok": false, "error": "<코드>", "hint": "<아이·부모에게 보여 줄 한국어>"}`다. 입력 형식 오류(422)는 모든 엔드포인트에서 이 모양에 FastAPI의 `detail` 목록을 함께 준다. 기존 `/vision/judge`, `/mats/*`의 400·404는 예전대로 `{"detail": "..."}`.

### 그 밖

- `GET /games`: 기본 게임 10개(`docs/spec/games/*.json`)
- `GET /mats`: 매트 목록

## 7. 테스트

```bash
cd server
.venv/bin/python -m pytest
```

- API 키가 필요 없고 Claude를 부르지 않는다(`SMARTBALL_OFFLINE=1`을 테스트가 스스로 켬). LLM 경로(생성·고치기)는 가짜 클라이언트와, 실제 SDK + 가짜 HTTP 전송으로만 시험한다.
- `test_track.py`: 640×480 합성 프레임에서 `H`가 매트 네 모서리를 그린 자리(픽셀)로 보내는지, 공 `u, v`·mm 위치, 마커 3개면 성공·2개면 실패, 공이 없으면 `ball: null`, 큰 사진도 보낸 크기 기준 `H`, 속도(중앙값 50ms 미만). 끝에 track 속도(중앙값·p95)를 출력한다.
- `test_v1.py`: `/v1` 전부. 테스트마다 임시 SQLite 파일(`SMARTBALL_TEST_PG=postgresql://...`를 주면 같은 테스트를 Postgres에서, 테스트마다 스키마를 비우고 돌린다). 기기 ID 헤더, 닉네임·공·내 게임(같은 규칙 하나로)·카탈로그 ETag 304, 한 판 재전송(같은 답), 최고 기록(높을수록·낮을수록), AI 한도 초과 → 오프라인(가짜 Claude), 서울 자정 경계, 이번 주 순위, **기기끼리 서로 못 보고 못 바꾸는지**, 30일 지난 AI 글자 지우기, 예전 경로가 그대로 되는지.
- `test_edit.py`: 앞뒤 비교(`changes`), 오프라인 낱말 고치기, 가짜 Claude 응답(성공·범위 밖 값·게임 바꾸기·카메라 없음·거절·오류), API 오류 모양.
- 비전 테스트는 매트를 그린 뒤 3D 카메라(기울기 0~45°, 방향·회전·거리·화각 무작위)로 사진을 만들고, 빛나는 공(가운데 과노출 포함), 조명·화이트밸런스·감마·노이즈·흐림·JPEG, 마커 한 개 가림, 다른 색 공을 섞는다. 매트마다 30장. 끝에 매트별 평균·최대 오차(mm)를 출력한다.

## 8. 알려진 한계

- 정확도 숫자는 **합성 사진** 기준이다. 실제 iPhone 사진(LED 밝기, 흰 공 껍질의 빛 번짐, 그림자, 형광등 깜빡임)으로 다시 재야 한다. 색 범위는 `app/vision.py`의 `BALL_HUE`, `MIN_SAT`, `MIN_VAL`.
- 기울기 보정은 공이 지름 100mm 구라고 가정하고, 초점거리를 호모그래피에서 추정한다(안 되면 0.8 × 긴 변). 기울기가 클수록 오차가 커지니 앱에서 "위에서 찍어 줘"(45° 이내) 안내는 그대로 둔다.
- 공이 마커를 가리면 `MARKERS_MISSING`이 될 수 있다(마커 4개 중 3개만 보여도 됨).
- 매트 PDF 글자는 영어(ASCII)다. 한글 글꼴을 PDF에 넣지 않으려고 그렇게 했다.
