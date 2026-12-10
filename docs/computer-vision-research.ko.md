# 컴퓨터 비전(사람 감지) 기능 조사 기록

ThinkPad X1 Carbon Gen 11 (21HM, BIOS N3XET67W 1.42), Ubuntu 26.04, 커널 7.0.0-48.
조사일 2026-12-10. 이 문서는 조사 결과만 담고 있으며, 자동 잠금 데몬은 아직 만들지 않았다.

## 결론
- "컴퓨터 비전" 옵션은 **Intel IVSC가 아니다.** Lattice CrossLink-NX FPGA가 영상을 분석하고,
  결과를 Intel ISH(센서 허브)를 통해 **HID 커스텀 센서**로 내보낸다.
- 이 센서들은 리눅스에 이미 장치로 올라와 있고(`hid_sensor_custom`), `enable_sensor`에 1을 쓰면
  **추가 펌웨어나 드라이버 없이 동작한다.** 자리 비움은 약 3~4초, 복귀는 약 3초 안에 보고된다
  (신호음 재생과 이동 시간 포함).
- 호스트가 카메라를 스트리밍하지 않아도 동작하며, 그때 **흰색 카메라 LED는 켜지지 않는다**(사용자 확인).
- 셔터를 닫으면 "자리 비움"으로 보고되지만, 같은 순간 밝기/가용성 센서가 1→2로 바뀌므로 구분할 수 있다.

## 1. IVSC 쪽: 선언만 있고 쓰이지 않음
- ACPI에 `INTC1009`(`\_SB.PC00.SPI1.SPFD`, "Intel SPI OED Device")와 자식 `INTC100A`(`CVFD`,
  "Intel CVF Device")가 있다.
- `SPFD._CRS`는 BIOS 변수 `CVFS`로 SPI 버스를 고른다: `CVFS == 2`면 USB 브리지의 SPI
  (`\_SB.PC00.XHCI.RHUB.HS08.VSPI`), 아니면 네이티브 `\_SB.PC00.SPI1`.
- `SPI1`(PCI 00:1e.3)은 이 머신에 없고, USB 브리지 SPI(`spi1`, `spi_ljca`)에도 자식 장치가 없다.
  그래서 `mei_vsc_hw`(`vsc-tp`)는 로드만 되고 바인딩되지 않으며, `intel_vsc`, `ivsc-csi`, `ivsc-ace`도 없다.
  → `CVFS != 2`로 **추정**(값 자체는 root 없이 읽을 수 없어 미확인).
- 카메라 링크 `LNK0`(IR, OVTI9234)와 `LNK1`(RGB, INT3474)의 `_DEP`에는 `CVFD`가 없다.
  `DSC0/1`(INT3472), `HS08.VIC0/VIC1`(USB 브리지 I²C), `HS08.LFUD`에 의존한다.
- `/lib/firmware/intel/vsc/`에 `ivsc_fw.bin`, `ivsc_pkg_ovti2740_0.bin`은 있으나 쓰이지 않는다.

## 2. 실제 비전 칩: Lattice CrossLink-NX
- ACPI `LATT2021`(`\_SB.PC00.XHCI.RHUB.HS08.LFUD`, "Lattice FW Update Client Driver").
  `CUPN == 8`일 때만 정의되며, USB 브리지 `8086:0b63`(LJCA, USB 포트 HS08) 아래에 있다.
- 자원(`_CRS`): USB 브리지 GPIO 핀 0x03, 0x10, 0x0B, 0x13, 0x1B / SPI `HS08.VSPI` 8 MHz 모드 0 /
  I²C `HS08.VIC0` 주소 **0x30**. 리눅스에서는 `i2c-LATT2021:00`으로 보이고 드라이버는 없다.
  IR 센서(OV9234), 일루미네이터(LM3643, `INT347D`)와 같은 I²C 버스(`usb_ljca.ljca-i2c.0`)다.
- 어느 이미지 센서를 보는지(RGB/IR)는 **미확인**.

## 3. ISH HID 커스텀 센서
`/sys/bus/platform/devices/HID-SENSOR-2000e1.N.auto` (드라이버 `hid_sensor_custom`).
번호 N은 부팅마다 달라질 수 있으므로 이름(feature `200301`)으로 찾아야 한다. 2026-12-10 기준:

| N | 이름 (200301) | 제조사 / 모델 | 리포트 길이 |
|---|---|---|---|
| 4 | Lattice CLNX AI V0054 Sensor | Vendor 300 / CrossLink NX Sensor | 113 |
| 13 | Lattice CLNX Face Sensor | 〃 | 112 |
| 14 | Lattice CLNX Biometric Sensor | 〃 | 34 |
| 19 | Lattice CLNX Brightness Sensor | 〃 | 32 |
| 15 | Lenovo leave sense v0_0_3_5 | LENOVO | 35 |
| 16 | Lenovo approach sense v0_0_3_4 | LENOVO | 32 |
| 20 | Lenovo availability v0_0_3_6 | LENOVO | 31 |
| 21 | Lenovo biometric face v0_0_3_5 | LENOVO | 112 |
| 22 | Lenovo biometric human v0_0_3_5 | LENOVO | 34 |
| 17 | Biometric Presence Sensor | INTEL / Fused HuP Sensor | 41 |

같은 허브의 다른 센서: Lid Closed Detection(2), Physical Accelerometer(3, 5), Device Movement(6),
Shake Gesture(10), Simple DMD(11). `HID-SENSOR-20008f` 1개와 `200001` 3개는 드라이버 없음.

### 읽는 방법
- **sysfs `input-*-value` 폴링은 쓸 수 없다.** 항상 0이 나온다(폴링 응답은 페이로드가 비어 있음).
  게다가 센서가 켜진 상태에서는 10개 센서를 한 바퀴 읽는 데 약 2.7초가 걸린다.
- 실제 데이터는 센서가 밀어내는 입력 리포트이고, root 전용 `/dev/HID-SENSOR-2000e1.N.auto`에서 읽는다.
  레코드 형식: `u32 usage_id(0x2000e1)`, `u64 timestamp(CLOCK_REALTIME ns)`, `u32 length`, 원시 리포트.
- 리포트: 바이트 0 = 센서 상태, 바이트 1 = 이벤트(**6 = 센서가 보낸 데이터**, 5 = 폴링 응답),
  바이트 2~25 = 8바이트 타임스탬프 3개, **바이트 26부터 페이로드**.
- 센서를 켠 직후 첫 리포트는 신뢰도 0이고, 약 0.4초 뒤부터 정상 값이 온다.

### 페이로드 해석 (관찰에 의한 추정)
| 센서 | 페이로드(16진) 예 | 해석 |
|---|---|---|
| Lenovo leave sense | `01 61 e8 03 00 00 00 e1 00` | [0] 1=있음, 0=떠남 / [1] 신뢰도(53~98) / [2..5] 있음일 때 1000, 떠남일 때 0 |
| Lenovo approach sense | `02 00 00 00 e1 00` | 복귀 순간에만 1회. [0]은 실행마다 2,3,4,5로 달랐음(의미 미확인) |
| Lenovo availability | `01 01 00 41 9c` | [0] 1=정상, **2=가려짐/어두움** |
| Lattice CLNX Brightness | `01 00 00 00 e1 00` | [0] 1=정상, **2=가려짐/어두움**. 약 10 Hz로 계속 보고 |
| Lattice CLNX Biometric / Lenovo biometric human | `e8 03 00 00 61 01 26 02` | [0..3] 1000/0, [4] 신뢰도, [5] 1=있음 0=없음 |
| Biometric Presence Sensor | `e8 03 00 00 01 61 02 64 0f 00 00 00 00 11 00` | [0..3] 1000/400/0, [4] 있음, [5] 신뢰도, [6] 2↔0. 1~2초마다 갱신 |
| Lattice CLNX Face / Lenovo biometric face | `03 01 03 01 01 61 e3 01 95 01 6f 00 cc 00 ff 00 …` | [4] 얼굴 수(?), [5] 신뢰도, 이후 16비트 값들(483, 405, 111, 204, 255 등; 얼굴 위치·크기로 보임). **미해석** |
| Lattice CLNX AI V0054 | Face와 거의 같은 내용 + 앞쪽 플래그 | **미해석** |

## 4. 실험 기록
`tools/dev-presence-probe.sh`로 측정(신호음 1번=앉아 있기, 2번=2단계, 3번=3단계). 시각은 센서 켠 시점 기준.

| 로그 (`build/presence-probe-…`) | 조건 | 2단계 시작 → 감지 | 3단계 시작 → 감지 | 비고 |
|---|---|---|---|---|
| `20261210-194721` | 자리 비움, sysfs 폴링만 | – | – | 전부 0. 읽는 경로가 틀렸음 |
| `20261210-195017` | 자리 비움, 웹캠 꺼짐 | 12.0초 → 떠남 16.1초 | 28.7초 → 있음 31.9초 | 밝기/가용성은 계속 1. LED 안 켜짐 |
| `20261210-195118` | 자리 비움, 웹캠 켜짐(`--rgb`) | 13.8초 → 떠남 16.1초 | 31.3초 → 있음 34.6초 | 웹캠이 켜질 때 0.5초간 "떠남" 오감지 1회(1.9→2.4초) |
| `20261210-195925` | 앉은 채 셔터 닫기/열기 | 11.5초 → 떠남 + 밝기·가용성 2 (14.9초, 동시) | 28.2초 → 밝기·가용성 1 (29.5초), 있음 (30.9초) | 셔터와 실제 자리 비움을 구분 가능 |

`build/`는 gitignore 대상이라 로그는 이 컴퓨터에만 있다. 영상은 들어 있지 않다(숫자 리포트뿐).
다시 보려면: `tools/dev-presence-decode.py build/presence-probe-20261210-195925 15,19,20`

## 5. 아직 모르는 것
- 값 2가 셔터 전용인지, 어두운 방에서도 나오는지(밤에 측정 필요).
- 센서가 꺼진 상태(`enable_sensor=0`)에서 FPGA가 내부적으로 무엇을 하는지, 전력 소모.
- 절전(s2idle) 복귀 후에도 `enable_sensor` 상태와 보고가 유지되는지.
- 덮개를 닫았을 때의 보고, 여러 사람이 있을 때, 마스크·옆모습 등에서의 동작.
- Face/AI 센서 필드의 의미(시선 감지, 어깨너머 엿보기 감지 등 Windows 기능과의 대응).
- IR 얼굴 인식(일루미네이터 점등, OV9234 스트리밍)과 동시에 쓸 때의 간섭.
- Windows에서 Lattice 드라이버가 FPGA에 따로 설정을 내려보내는지(리눅스에서는 기본 설정으로 동작 중).

## 6. 자동 잠금 설계 메모 (미구현)
- root 데몬이 leave / brightness(또는 availability) 센서를 켜고 `/dev/HID-SENSOR-…`를 읽는다.
- 잠금 조건: "있음 → 떠남" 전환 후 N초 지속 **그리고** 밝기/가용성 값이 1. 값이 2이면 잠그지 않는다.
- 보조 안전장치: 키보드/마우스 입력 중에는 잠그지 않음, 한 번도 "있음"을 본 적 없으면 잠그지 않음,
  잠금 해제 직후 유예 시간, 웹캠 시작 시의 0.5초 오감지를 걸러낼 지속 시간.
- 잠금은 `loginctl lock-session`. approach 이벤트로 화면을 깨우고 IR 얼굴 인식을 바로 시작할 수 있다.
- 켜고 끄는 스위치를 두고, 끄면 `enable_sensor=0`으로 되돌린다(LED 없이 상시 감지하는 기능이므로).

## 7. 재현 방법
```bash
# ACPI 덤프(root)와 디컴파일 — reference/는 gitignore 대상
mkdir -p reference/acpi && sudo sh -c 'cp /sys/firmware/acpi/tables/DSDT reference/acpi/DSDT.dat'
apt download acpica-tools && dpkg -x acpica-tools_*.deb /tmp/acpica   # 설치 없이 iasl 사용
/tmp/acpica/usr/bin/iasl -d reference/acpi/DSDT.dat                    # SPFD는 DSDT.dsl 56084행 부근

# 센서 측정과 해석
tools/dev-presence-probe.sh [--rgb] [앉아있기_초] [2단계_초] [3단계_초]
tools/dev-presence-decode.py build/presence-probe-<시각> [센서번호,…]
```
