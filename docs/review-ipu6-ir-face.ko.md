# ipu6-ir-face 코드 점검 (2026-12-09)

대상: `vendor/ipu6-ir-face` @ 4df1cee (carboniste-it/ipu6-ir-face)
기준 시스템: ThinkPad X1 Carbon Gen 11 (21HM), Ubuntu 26.04 "resolute", 커널 7.0.0-44.44, Secure Boot 켜짐
비교 원본: `reference/ubuntu-7.0.0-44.44/` (우분투 공식 linux-source-7.0.0 7.0.0-44.44에서 추출)

## 1. 커널 쪽 (DKMS)

| 항목 | 결과 |
|---|---|
| upstream-patches 0001, 0002 | 우분투 7.0.0-44 소스에 **깨끗하게 적용됨** (0002는 10줄 offset) |
| `dkms/ipu-bridge.c` | 우분투 소스보다 **오래된 7.0 트리** 기반. XPS 9340/9440 upside-down 처리 구조가 옛 형식이고, `SONY471A` 항목이 중복됨. X1C11 동작에는 영향 없음 |
| `dkms/ipu6/ipu6-isys.c` | 우분투에 있는 `v4l2_async_nf_cleanup()` 에러 경로 수정이 빠져 있음 (구버전) |
| `dkms/ipu6/ipu6.c` | 우분투와 다르지만 DKMS가 core 모듈은 설치하지 않으므로 무관 |
| `dkms/ipu6/ipu6-isys-mcd-phy.c` | 패치 내용과 동일 (안 쓰는 `x1_port1_config_regs`만 남아 있음) |
| psys 호환성 | 우분투의 `intel-ipu6-psys`는 core(`intel-ipu6`)에만 의존 → isys 교체로 psys/RGB 경로가 깨질 위험은 낮음 |
| `ov9234.c` | 현재 커널 헤더로 빌드 성공 확인 |

**결론:** vendored 소스를 그대로 쓰지 말고, **우분투 7.0.0-44 원본 + 패치 2개 + ov9234.c**로 DKMS를 다시 구성하는 게 안전함.
그러면 교체되는 모듈이 현재 커널과 패치 2개만큼만 달라짐.

## 2. ov9234.c 드라이버

- ov2740 드라이버(Intel, 2020) 템플릿 기반. 레지스터 테이블 305개는 윈도우 I2C 트레이스에서 추출.
- 리셋 GPIO와 19.2MHz MCLK는 INT3472(discrete)에서 받음. 프라이버시 LED(`OVTI9234_00::privacy_led`)는 v4l2 core가 스트림 시작/종료 시 자동으로 켜고 끔.
- `_DDN == "6BF115T2"`일 때만 probe 됨 → 같은 모델의 다른 IR 모듈이면 바인딩 안 됨. **이 노트북의 _DDN은 아직 확인 안 함** (`acpidump` 필요, root).
- 노출, 게인, 테스트패턴 제어 레지스터는 ov2740 템플릿 값을 그대로 씀. 스트림 시작 시 `__v4l2_ctrl_handler_setup()`이 기본값을 써서 트레이스 값을 덮어씀:
  - 노출 0x190 → 0x324
  - 아날로그 게인 0x40 → 0x10
  동작은 한다고 하지만 윈도우 설정과 다름. 나중에 화질과 인식률을 튜닝할 때 볼 부분.
- 에러 경로와 runtime PM은 무난함. 큰 결함은 없음.

## 3. 사용자 공간

| 파일 | 메모 |
|---|---|
| `install.sh` | root로 실행. `/usr/local/libexec`에 설치, systemd 서비스 활성화, **`pam-auth-update --package`로 common-auth에 자동 추가** → sudo, su, polkit, 로그인 전부에 얼굴 인증이 붙음 |
| `cloc-face-authd` | root 데몬, `/run/cloc-face-auth.sock` (0666). SO_PEERCRED로 본인 계정만 인증 요청 가능, 등록은 root만 가능. 생체 인식 후 IR LED를 깜빡여서 실제 얼굴인지 확인 (임계값은 "provisional"로 표기됨) |
| `cloc-ir-led` | LM3643(0x63)에 I2C로 직접 씀. torch 0x3F ≈ 89mA. **데몬이 SIGKILL이나 크래시로 죽으면 LED가 켜진 채 남을 수 있음** (torch 모드는 하드웨어 타임아웃이 없음) |
| `cloc-ir-after` | `v4l2-relayd.service` 재시작 → 우분투에서는 `PartOf=`로 `@default`까지 같이 재시작됨 (OK) |
| `ir-face.conf` | 기본값 `RGB_LOOPBACK=/dev/video42`. **이 시스템은 `/dev/video0`** 이므로 수정 필요 |
| `cloc-ir-relay.service` | 주석에 나오는 `cloc-ir-prepare`는 존재하지 않음 (흔적) |
| `__pycache__/*.pyc` | 실수로 커밋된 바이트코드. 설치에 쓰이지 않음, 무시 |

악성 코드나 외부 통신은 없음. 소켓, PAM, 셸 스크립트 모두 로컬 전용.

## 4. 이 시스템에 맞춰 바꿀 것 (제안)

1. DKMS를 우분투 7.0.0-44 원본 + 패치 2개 기반으로 재구성. 커널이 7.0.0-48로 올라가면 그 버전 소스로 다시 맞춤.
2. Secure Boot: Ubuntu DKMS의 MOK 자동 서명 확인 (`v4l2loopback`이 이미 로드되므로 키는 등록돼 있을 가능성 높음).
3. 설치 전에 `_DDN`을 확인하고 CSI 포트를 확인.
4. 1차 목표는 **IR 영상 캡처만**. PAM 연결은 영상 확인 후 별도 단계로 진행하고, 적용 범위는 처음에 잠금화면과 로그인으로만 한정.
5. LED 안전장치 추가: 서비스 `ExecStartPre`와 `ExecStopPost`에서 `cloc-ir-led off` 실행.
6. `ir-face.conf`의 `RGB_LOOPBACK=/dev/video0`.
