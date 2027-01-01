# 하드웨어

지름 100 mm 공과 무선 충전 받침대입니다. 모양은 모두 CadQuery 코드로 만들고, 치수는 `cad/*_parameters.json`에 있습니다.

## 출력할 파일

흰색 PLA로 출력했습니다.

| 부품 | 파일 |
|---|---|
| 아래 반구, 코일 누르개 | [`shell_bottom5.stl`](exports/H0.8_shell5/print_stl/shell_bottom5.stl), [`coil_press.stl`](exports/H0.8_shell5/print_stl/coil_press.stl) |
| 위 반구 | [`shell_top6.stl`](exports/H0.8_shell6/print_stl/shell_top6.stl) |
| 안쪽 통 | [`exports/H0.8_core2/print_stl/`](exports/H0.8_core2/print_stl/) |
| 스피커 컵 | [`speaker_cup.stl`](exports/H0.8/print_stl/speaker_cup.stl) |
| 충전 받침대 | [`exports/H0.8_dock4/print_stl/`](exports/H0.8_dock4/print_stl/) |

위 반구는 점 표시에 맞춰 올리고 시계 방향으로 20° 돌려 닫습니다. 출력물은 마지막 몇 도가 뻑뻑해서, 걸림 돌기를 조금 갈아야 할 수 있습니다.

## 폴더

- `cad/`: 설계 코드와 치수. 파일 이름의 번호가 클수록 나중 버전입니다.
- `exports/`: 출력용 STL과 STEP
- `bom/`: 부품 목록. 초기 계획을 적은 것이라 실제로 쓴 부품과 조금 다릅니다.

배터리를 쓰는 기기입니다. 충전 칩을 거치지 않고 배터리에 전원을 바로 연결하지 마세요.
