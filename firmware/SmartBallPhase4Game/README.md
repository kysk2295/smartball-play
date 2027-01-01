# SmartBallPhase4Game — 명세 v1 펌웨어

[명세 v1 §1 BLE](../../docs/spec/README.md)을 그대로 구현한 공 펌웨어다. 공은 동작 이벤트만 보내고, 게임 진행은 앱이 한다.
보드: Seeed XIAO nRF52840 Sense. 펌웨어 버전 `4.1.1`.

> 상태 (2026-11-09): 컴파일과 PC 단위 테스트까지 했다. **실제 보드에 올려 본 적은 아직 없다.** 아래 "벤치 테스트" 순서대로 확인하고 기준값을 조정한다.

## 파일

| 파일 | 내용 |
|---|---|
| `SmartBallPhase4Game.ino` | setup/loop, BLE(서비스·특성·광고), IMU 읽기, 명령 처리, 상태 메시지 |
| `Config.h` | **조정할 값은 전부 여기.** 빌드 스위치(공 A/B, 원시값 출력, 배터리) |
| `Protocol.h/.cpp` | 명령 해석(`C,...`), 메시지 만들기(`E`/`S`/`A`). 아두이노 없이 PC에서도 컴파일됨 |
| `Motion.h/.cpp` | 동작 감지 7종 + 자이로 영점. PC에서도 컴파일됨 |
| `Feedback.h/.cpp` | LED 띠(D1, 전원 D2), 진동(DRV2605L), 보드 RGB LED 따라 켜기, 패턴 |
| `Battery.h/.cpp` | 배터리 %와 부족 상태, 충전 전기가 들어오는지. PC에서도 컴파일됨 |
| `SoundStream.h/.cpp` | 삐 소리와 음성 풀기·버퍼. PC에서도 컴파일됨 |
| `Sound.h/.cpp` | 스피커 앰프(MAX98357A, I2S D8/D9/D10, SD D3) 켜고 끄기 |
| `test/` | PC 단위 테스트 (`run_host_tests.sh`) — 아두이노 빌드에는 들어가지 않음 |

## 빌드·업로드

필요한 라이브러리 (한 번만):

```sh
arduino-cli lib install "Adafruit NeoPixel" "Adafruit DRV2605 Library" "Seeed Arduino LSM6DS3"
```

컴파일·업로드:

```sh
cd firmware/SmartBallPhase4Game
arduino-cli compile --fqbn Seeeduino:nrf52:xiaonRF52840Sense .
arduino-cli upload  --fqbn Seeeduino:nrf52:xiaonRF52840Sense -p /dev/cu.usbmodemXXXX .
```

- 빌드 마지막 단계(UF2/zip 생성)가 `python` 명령을 찾는다. macOS에 `python3`만 있으면 `Error ... "python": executable file not found`가 난다. 이때는 `python` → `python3` 링크를 PATH에 하나 만들어 주면 된다(예: `mkdir -p ~/bin && ln -s "$(which python3)" ~/bin/python && export PATH=~/bin:$PATH`).
- 크기(공 A, 기본 설정): 플래시 134,796 B (16%), RAM 전역 15,200 B (6%).

빌드 스위치 (`--build-property "compiler.cpp.extra_flags=..."`로 준다. `build.extra_flags`를 쓰면 보드 기본 플래그가 지워져 빌드가 깨진다):

| 플래그 | 효과 |
|---|---|
| `-DSB_BALL_ID_B` | 공 B: 이름 `SmartBall-B`, CAPTURE 색 청록(0,255,255). 없으면 공 A(`SmartBall-A`, 자홍 255,0,255) |
| `-DSB_STREAM_RAW=1` | 시리얼로 6축 원시값 CSV를 100Hz로 출력(`tools/capture_imu.py`와 같은 8열). 이벤트도 계속 나옴 |
| `-DSB_READ_BATTERY=1` | 배터리 %를 읽어 `S`에 넣음(P0.14 LOW + P0.31 ADC, 3.3V=0% ~ 4.2V=100% 직선). 기본은 끔 → `-1` |

예: 공 B + 원시값 출력

```sh
arduino-cli compile --fqbn Seeeduino:nrf52:xiaonRF52840Sense \
  --build-property "compiler.cpp.extra_flags=-DSB_BALL_ID_B -DSB_STREAM_RAW=1" .
```

### 무선 업데이트 (USB 없이)

4.1.0부터 `BLEDfu`가 들어 있다. 빌드 결과 폴더의 `.zip`을 아이폰의 "nRF Device Firmware Update" 앱으로 보낸다. 아직 실제 공으로 해 보지 않았다. 암호가 없어서 가까이 있는 다른 사람도 업데이트를 시작할 수 있다.

## BLE

| 항목 | 값 |
|---|---|
| 광고 이름 | `SmartBall-A` / `SmartBall-B` (스캔 응답에 들어 있음) |
| 서비스 | `12345678-1234-5678-1234-56789abcdef0` |
| 이벤트 (read + notify) | `...def1` — `E`, `S`, `A` 메시지 모두 여기로 |
| 명령 (write, write without response) | `...def2` |

- 앱이 이벤트 특성의 알림(notify)을 켜는 순간 `S`를 한 번 보내고, 연결된 동안 30초마다 보낸다.
- `boot`는 부팅마다 하드웨어 난수로 정하는 4자리 16진수, `seq`는 부팅 후 1부터(65535 다음 0).
- 연결이 없어도 이벤트는 만들어지고 `seq`는 올라간다(시리얼에만 찍힘). 앱은 seq 건너뜀을 볼 수 있다.
- 연결이 끊기면 LED·진동을 끈다(조종하는 앱이 없으므로).

## 이벤트 (공 → 앱)

모든 감지는 IMU를 100Hz로 읽어서 한다(옛 펌웨어는 20Hz). 가속 ±16g, 자이로 ±2000°/s로 설정.

| 메시지 | 언제 | 감지 방법 (값은 `Config.h`) | 도배 방지 |
|---|---|---|---|
| `E,n,SHK,0.82` | 흔들기 1회 | SHAKE v0.6 그대로(가속 변화 ≥0.25g + 회전 ≥150°/s 두 번 / 회전 방향 뒤집힘 두 번, 0.8초 창). 실측으로 맞춘 값이라 **20Hz(50ms마다)로만 판정**한다 | 쿨다운 1초, 조용 0.1초 또는 1.5초 뒤 재무장 |
| `E,n,MOV` | 움직이기 시작 | 가속 변화 ≥0.10g 또는 회전 ≥30°/s가 120ms 이어짐(60ms 이하 끊김 허용) | MOV/STP가 반드시 번갈아 나옴 |
| `E,n,STP,700` | 멈춤 확정 | MOV 뒤 위 기준 아래로 700ms 조용 → 조용했던 ms | 〃 |
| `E,n,SBR,4321` | 얼음 땡 깨짐 | `ARM,SBR` 뒤에만. 가만히(가속 변화 ≤0.05g, 회전 ≤10°/s) 300ms 지나면 "버티는 중". 벗어남이 20ms 이어지거나 기준의 3배를 넘으면 깨짐 → 가만히 시작부터 깨질 때까지 ms | ARM 한 번에 1회 |
| `E,n,SPN,212,37` | 돌리기 끝 | `ARM,SPN` 뒤에만. 회전 ≥180°/s가 250ms 이어지면 시작. 회전축(자이로 벡터 평균) 방향 성분을 적분. 60°/s 아래로 400ms면 끝 → 최고 rpm, 총 바퀴(내림) | ARM 한 번에 1회. 1바퀴 미만은 헛시작으로 보고 계속 기다림. 60초 넘으면 강제 보고 |
| `E,n,IMP,2.4` | 충격 | 가속 크기 ≥1.5g → 40ms 안의 최대값(소수 1자리) | 다음 충격까지 400ms 쉼 |
| `E,n,THR,250` | 던짐 후보 | 가속 크기 <0.3g가 80ms 이상, 0.5g 이상으로 돌아오면 끝 → 자유낙하 ms | 300ms 쉼 |
| `S,0A1B,4.1.1,-1` | 상태 | 알림 켤 때 + 30초마다 | |
| `A,12,OK` / `A,12,ERR` | 명령 응답 | | |

- **자이로 영점:** LSM6DS3는 가만히 있어도 자이로가 수 °/s 나올 수 있어 SBR의 10°/s 기준을 망친다. 그래서 1초 동안 완전히 가만한 구간(축마다 가속 흔들림 ≤0.03g, 자이로 ≤4°/s)이 생길 때마다 그 평균을 영점으로 쓴다. 부팅 후 1초는 공을 가만히 두는 게 좋다. SHK만 옛 튜닝 그대로 영점 보정 전 값을 쓴다.
- SBR의 "가속 변화"는 `||a|-1|`이 아니라 버티기 시작할 때 가속 벡터(천천히 따라감, 시정수 약 0.5초)와의 차이다. 천천히 기울어지는 건 봐주고, 툭 치는 건 잡는다.
- 던지면 보통 `THR` + `MOV` + 잡을 때 `IMP`가 같이 나온다. 앱은 필요한 것만 쓰면 된다.

## 명령 (앱 → 공)

| 명령 | 동작 | ERR 조건 |
|---|---|---|
| `C,id,LED,r,g,b` | LED 전체 한 색. `0,0,0`이면 끄고 D2 LOW(띠 전원 차단). 돌던 패턴은 취소 | 0~255 밖, 개수 틀림 |
| `C,id,VIB,ms` | 진동 ms. `0`이면 멈춤 | 2000 초과 |
| `C,id,PAT,이름` | 아래 패턴 | 모르는 이름 |
| `C,id,MODE,GAME` / `IDLE` | GAME = 감지 켬(부팅 기본값). IDLE = 감지 끔, LED·진동 끔, IMU 10Hz(영점만 갱신). 모드가 바뀌면 감지 상태 초기화(SBR/SPN 해제, MOV/STP는 STILL) | 다른 값 |
| `C,id,ARM,SBR` / `SPN` | 그 측정을 새로 시작(이미 진행 중이면 처음부터) | |
| `C,id,ARM,MOV` / `STP` | MOV/STP 상태를 STILL로 되돌림(지금 움직이고 있으면 MOV가 다시 나옴) | |
| `C,id,ARM,SHK` / `IMP` / `THR` | 그 감지의 쿨다운을 지움 | 그 외 이벤트 이름 |

- id는 1~99 (명세 v1: 가장 긴 명령 `C,99,LED,255,255,255`도 20바이트). 형식이 틀리면 `A,id,ERR`, id조차 못 읽으면 `A,0,ERR`.
- 대소문자 구분(명세대로 대문자).
- 명령은 32바이트까지 받는다(아래 열린 문제 1).
- 명령은 BLE 콜백에서 큐(8개)에 넣고 loop에서 처리한다. 시리얼 모니터에 같은 줄을 쳐도 똑같이 동작한다(응답은 시리얼에 `TX,A,...`).

### 패턴

모든 패턴은 millis 기반이라 loop를 멈추지 않는다. 끝나면 마지막 `LED` 명령 색으로 돌아간다.

| 이름 | LED | 진동 |
|---|---|---|
| `OK` | 초록 150ms·꺼짐 100ms × 2 | 80ms |
| `FAIL` | 빨강 800ms | 600ms |
| `TICK` | 그대로 | 40ms |
| `BOOM` | 빨강 100ms·꺼짐 100ms × 5 | 800ms |
| `GO` | 흰색 250ms | 없음 |
| `CAPTURE` | 공 A 자홍(255,0,255), 공 B 청록(0,255,255) 고정. **다음 LED/PAT 명령까지 유지** | 없음(돌던 진동도 멈춤) |

### 출력 하드웨어 (H0.6)

- LED 띠 13개(`kLedCount`), D1 데이터, D2 HIGH = 띠 전원. 꺼진 상태에서 켤 때는 D2를 먼저 올리고 2ms 뒤에 데이터를 보낸다.
- **띠 전류 제한 0.3A:** 픽셀당 채널 255 = 약 20mA로 계산해 r+g+b 합이 294를 넘으면 비율대로 줄인다. 그래서 띠에서는 자홍이 (147,0,147), 흰색이 (98,98,98) 정도로 나간다(색상은 그대로).
- 진동: DRV2605L(I2C 0x5A, D4/D5 = `Wire`, IMU는 내부 `Wire1`). ERM, 실시간(RTP) 모드로 세기 `kVibStrength`를 ms 동안 준다. 부팅 때 칩이 없으면 그냥 계속 동작하고, 진동 대신 **보드 LED를 흰색으로 짧게(최대 150ms) 깜빡**인다.
- 보드 RGB LED(능동 LOW)는 LED 색을 따라 켠다(채널 ≥64이면 켬). 맨 보드로도 시연 가능. BLE 연결 LED 자동 깜빡임은 껐다.
- 앰프 SD(D3)는 소리를 낼 때만 HIGH. 삐 소리는 `C,<id>,BEEP,<Hz 200~6000>,<ms 1~2000>`, 음성은 소리 특성(`…def3`)으로 온다: 묶음 모양은 `SoundStream.h` 맨 위.
- 음성은 16 kHz 모노 IMA ADPCM(약 8 KB/s). 버퍼 약 5.6초, 0.27초 모이면 재생. 끝나면 시리얼에 `SOUND,packets=…,dropped=…,gaps=…,underruns=…,peak=…`(peak 0 = 빈 소리가 왔다).
- 말하는 크기는 `SoundStream.cpp`의 `kSpeechGain`, 삐 소리는 `Config.h`의 `kBeepLevel`.

## 시리얼 디버그 (115200)

```
SmartBall Phase4 fw 4.1.1 boot 3F2A haptic none (onboard LED blink)
BLE_ADVERTISING,SmartBall-A
EVENT,12345,E,3,SHK,0.82      <- 감지 시각(ms), 보낸 메시지
TX,E,3,SHK,0.82               <- 보낸 줄(연결 없으면 BLE로는 안 감)
CMD,C,5,LED,255,0,0           <- 받은 명령
TX,A,5,OK
SPN_WARNING,...               <- 자이로가 2000°/s에서 잘림(rpm은 최소값)
```

## 조정할 값 (`Config.h`)

| 묶음 | 값 | 바꿀 때 |
|---|---|---|
| MOV/STP | `kMoveAccelDeltaG` 0.10, `kMoveGyroDps` 30, `kMoveConfirmMs` 120, `kStopQuietMs` 700 | 굴러가다 멈췄는데 STP가 늦으면 `kStopQuietMs`↓, 손에서 미세 떨림에 MOV가 뜨면 기준↑ |
| SBR | `kSbrStillAccelG` 0.05, `kSbrStillGyroDps` 10, `kSbrSettleMs` 300, `kSbrBreakConfirmMs` 20 | 규칙 `tolerance` EASY/NORMAL/HARD를 나중에 이 두 기준(예: ×2 / ×1 / ×0.6)으로 연결 |
| SPN | `kSpinStartDps` 180, `kSpinStopDps` 60, `kSpinStopQuietMs` 400 | H3 실물 공·외피마다 다시 확인 |
| IMP | `kImpactThresholdG` 1.5, `kImpactRefractoryMs` 400 | 흔들기 중에도 1.5g를 넘을 수 있음 → 실측 후 |
| THR | `kFreeFallEnterG` 0.3, `kFreeFallMinMs` 80 | 회전하며 던지면 원심가속도로 0.3g 아래로 안 내려갈 수 있음 |
| SHK | v0.6 값 | 바꾸지 말 것(실측 튜닝값). 바꾸면 `tools/analyze_reliability.py`로 다시 검증 |
| 출력 | `kLedCount` 13, `kLedMaxCurrentMa` 300, `kVibStrength` 0x7F | 실제 띠 개수·모터 세기 |

원시값으로 기준을 맞출 때: `SB_STREAM_RAW=1`로 빌드 → `tools/capture_imu.py`로 기록(8열 CSV만 골라 저장하므로 EVENT 줄이 섞여도 됨).

## PC 단위 테스트

```sh
firmware/SmartBallPhase4Game/test/run_host_tests.sh
```

`Protocol`(명령 해석 성공·실패 30여 가지, 메시지가 최악의 값에서도 20바이트 이하)과 `Motion`(가짜 100Hz 데이터로 영점, MOV/STP 번갈아, SBR 버티기·기울기 허용·깨짐, SPN 200rpm 10바퀴·헛시작, IMP 최대값·쉼, THR 시간, SHK 쿨다운)을 확인한다. 2026-11-09 기준 108개 확인 모두 통과.

## 벤치 테스트 (Mac + 맨 보드)

준비: 보드에 업로드 → 시리얼 모니터(115200) 열어 두기 →

```sh
.venv/bin/python tools/ble_v1_client.py            # 공 B면 --name SmartBall-B, 기록은 --log bench.csv
```

연결되자마자 `S,xxxx,4.1.1,-1`이 보여야 한다(30초마다 다시). 키보드 입력은 `led 255 0 0`, `vib 300`, `pat OK`, `mode IDLE`, `arm SBR`, `off`, `stats`, `q`. id는 자동으로 붙고 응답까지 걸린 ms가 표시된다.

| 확인 | 하는 법 | 기대 |
|---|---|---|
| 명령 응답 | `led 255 0 0` → `led 0 0 0` → `vib 300` → `pat PARTY` | `A,n,OK` ×3, 마지막 `A,n,ERR`. 보드 LED 빨강 → 꺼짐 → 흰 깜빡(DRV 없음) |
| 패턴 | `pat OK`, `pat FAIL`, `pat BOOM`, `pat GO`, `pat TICK` | 표대로 깜빡이고 끝나면 이전 LED 색으로 돌아옴. 그동안 이벤트가 끊기지 않음 |
| CAPTURE | `pat CAPTURE` → 10초 기다리기 → `pat OK` → `led 0 0 0` | 자홍(B는 청록)이 계속 유지, 진동 없음. OK는 그 위에 잠깐 초록을 보여 주고 다시 CAPTURE 색으로 돌아옴. `led 0 0 0`에서 꺼짐 |
| SHK | 손목으로 세게 흔들기 1초 | `SHK` 1회, 계속 흔들면 1~1.5초에 1회 이하 |
| MOV/STP | 책상에서 공(보드)을 1초 밀었다 놓기, 5번 | `MOV`·`STP,7xx`가 정확히 번갈아 5쌍 |
| SBR | `arm SBR` → 3초 가만히 들고 → 툭 움직이기 | `SBR,약 3000` 1회. 다시 움직여도 안 나옴. 가만히 들고 숨만 쉬어도 깨지면 기준 완화 필요 |
| SPN | `arm SPN` → 책상 위에서 보드를 팽이처럼 돌리기 | 멈춘 뒤 `SPN,rpm,바퀴`. 손으로 살짝 돌린 반 바퀴는 무시되고 계속 대기 |
| IMP | 책상을 보드로 톡 치기 / 손바닥에 탁 | 2g 넘을 때만 `IMP,x.x` 1회(튕김은 0.4초 안에 무시) |
| THR | 쿠션 위 30cm 정도에서 떨어뜨리기 | `THR,약 250` (+ `MOV`, 착지 `IMP`) |
| MODE | `mode IDLE` 뒤 흔들기 → `mode GAME` | IDLE에서는 이벤트 없음, LED 꺼짐 |
| 재연결 | 클라이언트 끄고 다시 실행 | 끊길 때 LED 꺼짐, 다시 연결하면 `S`와 이어지는 seq |

DRV2605L·LED 띠를 단 공에서는 같은 순서로 실제 진동·띠 색, D2 전원 차단(꺼짐일 때 띠 대기전류 0)을 확인한다.

## 열린 문제 / 결정한 것

1. ~~명령 20바이트 초과~~ → 명세 v1에서 명령 id를 1~99로 줄여 해결 (2026-11-09).
2. ~~IMP 기준~~ → 기본값을 1.5g(가장 엄격한 HARD)로 낮추고, EASY 3g·NORMAL 2g는 앱이 보고된 g 값으로 거른다 (명세 v1, 2026-11-09).
3. **SBR 허용 단계:** `tolerance` EASY/NORMAL/HARD를 전달하는 명령이 명세에 없다. 지금은 NORMAL 한 가지.
4. **IMP 최대값이 실제보다 작게 나옴:** 100Hz로 읽고 가속 필터 대역 100Hz(라이브러리 기본)라 짧은 충격의 꼭대기를 놓친다. "몇 g"는 상대 비교용으로만 쓴다. 정확히 하려면 IMU 하드웨어 웨이크업/FIFO를 쓰거나 더 빠르게 읽어야 한다.
5. **SPN 상한:** 자이로 ±2000°/s = 한 축 333rpm. 넘으면 시리얼에 `SPN_WARNING`을 찍고 잘린 값을 보낸다. 축이 기울면 조금 더 나온다.
6. **진동 중 감지:** 진동 모터가 IMU를 흔들어 MOV/SBR을 건드릴 수 있다(H0.6 체크리스트 "진동 중 IMU 톡 감지 쉬기"). 실물 공에서 확인 후 필요하면 진동 중 SBR/MOV를 잠깐 쉬게 한다. 명세상 앱이 버티기 중에는 진동을 보내지 않는 것으로 정리하는 편이 간단하다.
7. **배터리:** 약 6초 평균 전압으로 %를 보낸다. 3.5V 아래면 LED와 소리를 끄고(진동은 됨) 5% 이하로 보고, 3.65V를 넘으면 다시 켠다. 바뀌면 바로 `S`를 보낸다. 배터리가 없으면 `-1`. 보호 상태는 실제 방전으로 시험하지 않았다.
8. **충전 (4.2.0):** P0.13을 LOW로 두어 약 100mA로 충전한다(보드 기본은 50mA). XIAO 5V 핀에 전기가 들어오는지(VBUS 감지)와 충전 칩의 ~CHG(P0.17)를 읽어 `S`의 다섯째 칸으로 보내고 시리얼에 `POWER,0|1|2`를 찍는다. 무선 충전도 5V 핀으로 들어오므로 닫은 공에서 앱으로 확인할 수 있다. 실제 공에서는 아직 확인하지 않았다.
9. **IDLE에서 DRV2605L 대기 모드**는 아직 없다.
10. 부팅 기본 모드는 GAME(앱이 MODE를 안 보내도 이벤트가 나오게).
