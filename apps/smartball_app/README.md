# SmartBall Play 앱 (iPhone, Flutter)

공(BLE) · 가상 공 · 게임 엔진 · 카메라 판정 · AI 게임 만들기. 약속은 [명세 v1](../../docs/spec/README.md)을 따른다.

- Flutter 3.22.3 / Dart 3.4.4 (Flutter를 올리지 말 것), Xcode, CocoaPods
- 최소 iOS 15

## 폴더

| 위치 | 무엇 |
|---|---|
| `lib/protocol/` | BLE 메시지 해석(`E`/`S`/`A`), 명령 만들기(`C,<id>,...`), `(boot, seq)` 중복 제거, 명령 id(1~99)·응답 추적 |
| `lib/ball/` | `BallLink`(공 하나의 공통 모양) ← `BleBall`(실제 공) / `VirtualBall`(가상 공), `BallManager`(A·B 자리) |
| `lib/game/` | 규칙 JSON 검사, 센서 게임 5종, 비전 라운드·점수 5종 (Flutter 없는 순수 Dart) |
| `lib/services/` | 서버 호출(`/vision/judge`, `/rules/generate`, `/health`), 서버 주소 저장, TTS |
| `lib/ui/` | 화면 (홈, 게임, 결과, AI 만들기, 설정, 가상 공 버튼판) |
| `assets/games/` | 기본 게임 10개 (`docs/spec/games/` 복사본 — 명세를 고치면 같이 복사) |
| `test/` | 메시지 해석·중복 제거·명령 추적·게임 10종 테스트 |

## 개발 PC에서

```bash
cd apps/smartball_app
flutter pub get
flutter test          # 전부 통과해야 함
flutter analyze
flutter run           # 시뮬레이터 (BLE·카메라는 안 됨 → 가상 공으로)
```

## iPhone에 설치하기 (무료 Apple ID)

1. iPhone을 USB로 Mac에 꽂고, iPhone에서 "이 컴퓨터를 신뢰"를 누른다.
2. iPhone **설정 → 개인정보 보호 및 보안 → 개발자 모드**를 켜고 재시동한다 (iOS 16 이상).
3. `open ios/Runner.xcworkspace`로 Xcode를 연다.
4. Xcode **Settings → Accounts**에서 `+` → Apple ID로 로그인한다 (무료 계정이면 "Personal Team").
5. 왼쪽 `Runner` 프로젝트 → `Runner` 타깃 → **Signing & Capabilities**
   - "Automatically manage signing" 켜기, Team = 내 Personal Team
   - **Bundle Identifier**를 남과 겹치지 않게 바꾼다 (예: `kr.smartball.app.내이름`)
6. 위쪽 기기 목록에서 내 iPhone을 고르고 ▶ (또는 터미널에서 `flutter run --release -d <기기>`).
7. 처음 실행하면 "신뢰하지 않는 개발자" 경고가 뜬다. iPhone **설정 → 일반 → VPN 및 기기 관리** → 내 Apple ID → **신뢰**.
8. 처음 쓸 때 블루투스·카메라·마이크·음성 인식·로컬 네트워크 권한을 모두 **허용**한다.

**주의: 무료 계정으로 설치한 앱은 7일 뒤 안 열린다.** 시연 전날 6번을 다시 하면 된다 (데이터는 남음). 무료 계정은 동시에 앱 3개까지.

## 서버에 연결하기

서버(`server/`, Python FastAPI)는 Mac에서 돌고, iPhone과 **같은 Wi-Fi**여야 한다.

1. Mac에서 서버를 `0.0.0.0:8000`으로 띄운다 (`127.0.0.1`이면 폰에서 못 붙음).
2. Mac IP 확인: `ipconfig getifaddr en0` (예: `192.168.0.23`)
3. 앱 홈 오른쪽 위 ⚙ → 서버 주소에 `http://192.168.0.23:8000` → **저장하고 연결 확인** → "서버 연결 성공!"
   - 기본값은 예시 주소라 꼭 바꿔야 한다. 주소는 폰에 저장된다.
   - 안 되면: 같은 Wi-Fi인지, Mac 방화벽, iPhone 설정 → SmartBall → 로컬 네트워크 허용.

서버를 쓰는 곳: 비전 게임 사진 판정(`POST /vision/judge`), AI로 게임 만들기(`POST /rules/generate`).
서버가 없어도 센서 게임 5종은 되고, 비전 게임은 **"직접 고르기"**로 공이 멈춘 칸을 손으로 골라 진행할 수 있다.

## 가상 공 (공 없이 놀기·시연)

- 홈의 공 A/B 칸에서 **가상 공**을 누르거나, 게임 시작 화면의 "가상 공 A 쓰기"를 누른다.
- 게임 화면 아래에 노란 버튼판이 생긴다: 흔들기(SHK) · 움직임(MOV) · 멈춤(STP) · 버티다 흔들림(SBR) · 돌리기(SPN) · 살짝 충격(IMP 1.0g) · 쾅 충격(IMP 3.5g) · 던짐(THR).
- 버튼은 실제 공과 **똑같은 줄**(`E,<seq>,SHK,0.80` 등)을 만들어 같은 해석·중복 제거를 거친다. 앱이 보낸 명령(`C,<id>,PAT,OK` 등)은 버튼판에 "받은 명령"으로 보이고 `A,<id>,OK`로 답한다.
- 공 2개 게임(얼음 땡 기본값)은 가상 공 A·B를 둘 다 켠다. 실제 공 하나 + 가상 공 하나도 된다.

예: 10초 흔들기 → 시작! → "흔들기" 5번 / 얼음 땡 → 음악 10초 뒤 "멈춰!" → 버티는 동안 "버티다 흔들림"을 누르면 탈락 / 타깃 굴리기 → "움직임" → "멈춤" → 사진 찍기 또는 직접 고르기.

## 게임 엔진이 정한 것 (명세에 없는 부분)

- **흔들기**: 혼자면 목표에 닿는 순간 성공. 여럿(번갈아)이면 시간 끝까지 흔든 횟수로 비교. 공 2개면 먼저 목표에 닿은 사람.
- **폭탄 돌리기**: 째깍(on_event) 간격 1.5초 → 터질 때쯤 0.4초(tick_speedup), 4초 동안 움직임(MOV 등)이 없으면 두 배 빠르게. 터지면 누가 들고 있었는지 버튼으로 고름. 점수 = 살아남은 라운드.
- **얼음 땡**: "멈춰!" 때 `PAT,GO`(진동 없음) + `ARM,SBR`. tolerance는 멈춘 직후 봐주는 시간(EASY 1.5초, NORMAL 0.8초, HARD 0.3초)으로 쓰고, 그 사이 SBR은 무시하고 다시 ARM.
- **팽이 왕**: 차례마다 `ARM,SPN`, 20초 안에 SPN이 없으면 0. 점수 = 가장 좋은 기록.
- **살금살금 배달**: 공은 1.5g 이상 충격마다 IMP를 보내고, 앱이 g로 거른다(EASY ≥3.0, NORMAL ≥2.0, HARD ≥1.5g이면 깨짐). MOV 뒤 STP 한 번 = 배달 한 구간, "배달 완료" 버튼으로도 셈. 공 1개는 다 같이 한 팀.
- **비전**: 공이 손에 있을 때(READY)만 on_event 진동, MOVING·STOPPED·판정 중에는 진동 패턴을 막음. 멈춘 뒤 사진 전에 다시 움직이면 MOVING으로 돌아감. SCORED 뒤 "다시 찍기"는 그 투구 결과를 바꾸고 기록을 남김.
- 혼자 할 때 성공 기준은 대체로 "차례의 절반 이상 성공"(타깃 굴리기는 총점 ≥ 가운데 점수, 팽이는 한 번이라도 기록).
