// SmartBall Play — Phase 4 game firmware (BLE protocol v1, docs/spec/README.md §1)
//
// Board: Seeed XIAO nRF52840 Sense (FQBN Seeeduino:nrf52:xiaonRF52840Sense)
// Ball -> app : E,<seq>,SHK|MOV|STP|SBR|SPN|IMP|THR,...   S,<boot>,<fw>,<batt>,<power>   A,<id>,OK|ERR
// App -> ball : C,<id>,LED|VIB|PAT|MODE|ARM|BEEP,...   speech: see SoundStream.h
//
// Tabs: Config.h (all constants), Protocol.* (parser/formatter), Motion.* (detectors),
//       Feedback.* (LED strip, haptic, onboard mirror, patterns).
// Serial (115200): debug lines, and the same C,... commands can be typed there.

#include <Adafruit_TinyUSB.h>
#include <LSM6DS3.h>
#include <Wire.h>
#include <bluefruit.h>

#include "Battery.h"
#include "Config.h"
#include "Feedback.h"
#include "Motion.h"
#include "Protocol.h"
#include "Sound.h"
#include "SoundStream.h"

// ---------------------------------------------------------------------------
// BLE (UUIDs = 12345678-1234-5678-1234-56789abcdef0/1/2/3, little-endian bytes)
// ---------------------------------------------------------------------------
const uint8_t kServiceUuid[] = {0xF0, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12,
                                0x78, 0x56, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12};
const uint8_t kEventUuid[] = {0xF1, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12,
                              0x78, 0x56, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12};
const uint8_t kCommandUuid[] = {0xF2, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12,
                                0x78, 0x56, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12};

const uint8_t kAudioUuid[] = {0xF3, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12,
                              0x78, 0x56, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12};

BLEDfu wirelessUpdate;  // Nordic legacy DFU: new firmware without USB
BLEService ballService(kServiceUuid);
BLECharacteristic eventChar(kEventUuid);
BLECharacteristic commandChar(kCommandUuid);
BLECharacteristic audioChar(kAudioUuid);

LSM6DS3 imu(I2C_MODE, 0x6A);
motion::MotionEngine engine;
Feedback feedback;
Sound speaker;
Battery battery;
PowerInput powerInput;

bool imuOk = false;
proto::Mode mode = proto::Mode::Game;  // detection on from boot (bench-friendly)
uint16_t bootId = 0;
uint16_t eventSeq = 0;
uint32_t lastSampleAt = 0;
uint32_t lastStatusAt = 0;
uint32_t imuErrors = 0;
uint32_t lastBatteryAt = 0;
bool batteryRead = false;
volatile bool batteryWasLow = false;  // also read by the audio callback

// Flags set from BLE callbacks (BLE task), handled in loop().
volatile bool statusDue = false;
volatile bool disconnectedFlag = false;

// Command queue: single producer (BLE write callback) / single consumer (loop).
constexpr uint8_t kQueueSize = 8;
char commandQueue[kQueueSize][proto::kMaxCommandLen + 1];
volatile uint8_t queueHead = 0;  // written by producer
volatile uint8_t queueTail = 0;  // written by consumer
volatile uint32_t queueDrops = 0;

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
uint16_t randomBootId() {
  // nRF52 hardware RNG, used before the SoftDevice takes it over.
  uint16_t value = 0;
  NRF_RNG->CONFIG = RNG_CONFIG_DERCEN_Enabled;
  NRF_RNG->TASKS_START = 1;
  for (int i = 0; i < 2; ++i) {
    NRF_RNG->EVENTS_VALRDY = 0;
    while (NRF_RNG->EVENTS_VALRDY == 0) {
    }
    value = static_cast<uint16_t>((value << 8) | (NRF_RNG->VALUE & 0xFF));
  }
  NRF_RNG->TASKS_STOP = 1;
  return value;
}

// BQ25101 charger on the XIAO, not named in the board's variant.h.
constexpr uint8_t kPinChargeStatus = 23;  // P0.17 ~CHG, LOW = charging

void setupCharger() {
  // P0.13 LOW = about 100 mA (0.25 C for the 400 mAh cell). The board default is 50 mA.
  pinMode(PIN_CHARGING_CURRENT, OUTPUT);
  digitalWrite(PIN_CHARGING_CURRENT, LOW);
  pinMode(kPinChargeStatus, INPUT_PULLUP);  // a plain INPUT leaks current when idle
}

// 5 V on the XIAO 5V pin, from USB or from the wireless receiver.
void updatePower(uint32_t now) {
  uint32_t usb = 0;
  sd_power_usbregstatus_get(&usb);  // POWER registers belong to the SoftDevice
  const bool has5V = (usb & POWER_USBREGSTATUS_VBUSDETECT_Msk) != 0;
  if (!powerInput.update(has5V, digitalRead(kPinChargeStatus) == LOW, now)) return;
  Serial.print("POWER,");
  Serial.println(static_cast<int>(powerInput.state()));
  statusDue = true;
}

void setupBattery() {
#if SB_READ_BATTERY
  // XIAO nRF52840: P0.14 (VBAT_ENABLE) LOW connects the 1M/510k divider to P0.31.
  // Never drive P0.14 HIGH (Seeed wiki warning while charging).
  pinMode(VBAT_ENABLE, OUTPUT);
  digitalWrite(VBAT_ENABLE, LOW);
  analogReference(AR_INTERNAL_2_4);
  analogReadResolution(12);
  analogRead(PIN_VBAT);  // the first one after switching is off
  delay(5);
#endif
}

void updateBattery(uint32_t now) {
#if SB_READ_BATTERY
  if (batteryRead && now - lastBatteryAt < cfg::kBatterySampleMs) return;
  batteryRead = true;
  lastBatteryAt = now;
  battery.add(static_cast<int>(analogRead(PIN_VBAT) * (2400.0f / 4096.0f * 1510.0f / 510.0f)));
  if (battery.low() == batteryWasLow) return;
  batteryWasLow = battery.low();
  feedback.setDark(batteryWasLow);
  if (batteryWasLow) speaker.stop();
  statusDue = true;  // tell the app now, not at the next 30 s status
#else
  (void)now;
#endif
}

// Sends one protocol line: Serial always, BLE notify when someone listens.
void sendMessage(const char* message, int length) {
  if (length <= 0) return;
  Serial.print("TX,");
  Serial.println(message);
  if (Bluefruit.connected() && eventChar.notifyEnabled()) {
    const bool ok = eventChar.notify(reinterpret_cast<const uint8_t*>(message),
                                     static_cast<uint16_t>(length));
    if (!ok) Serial.println("BLE_NOTIFY,FAILED");
  }
}

void sendStatus(uint32_t now) {
  char buf[proto::kMaxMessageLen + 1];
  const int n = proto::formatStatus(buf, sizeof(buf), bootId, SB_FW_VERSION, battery.percent(),
                                    static_cast<int>(powerInput.state()));
  sendMessage(buf, n);
  lastStatusAt = now;
  Serial.print("BATTERY_MV,");
  Serial.println(battery.millivolts());
}

void sendEvent(const proto::MotionEvent& ev, uint32_t now) {
  ++eventSeq;  // 1, 2, ... 65535, 0, 1 ...
  char buf[proto::kMaxMessageLen + 1];
  const int n = proto::formatEvent(buf, sizeof(buf), eventSeq, ev);
  if (n <= 0) return;
  Serial.print("EVENT,");
  Serial.print(now);
  Serial.print(',');
  Serial.println(buf);
  if (ev.kind == proto::EventKind::Spn && engine.spnSaturated()) {
    Serial.println("SPN_WARNING,gyro clipped at 2000 dps; rpm is a lower bound");
  }
  sendMessage(buf, n);
}

// Executes one command line and answers A,<id>,OK|ERR (BLE + Serial).
void handleCommand(const char* line, uint32_t now) {
  Serial.print("CMD,");
  Serial.println(line);
  proto::Command cmd;
  bool ok = proto::parseCommand(line, cmd);
  if (ok) {
    switch (cmd.type) {
      case proto::CommandType::Led:
        feedback.setColor(cmd.r, cmd.g, cmd.b);
        break;
      case proto::CommandType::Vib:
        feedback.vibrate(cmd.vibMs, now);
        break;
      case proto::CommandType::Pattern:
        feedback.playPattern(cmd.pattern, now);
        break;
      case proto::CommandType::Mode:
        if (cmd.mode != mode) {
          mode = cmd.mode;
          engine.reset();  // fresh STILL state, SBR/SPN disarmed
          if (mode == proto::Mode::Idle) {
            feedback.allOff();
            speaker.stop();
          }
        }
        break;
      case proto::CommandType::Beep:
        ok = !batteryWasLow;
        if (ok) speaker.beep(cmd.beepHz, cmd.beepMs);
        break;
      case proto::CommandType::Arm:
        ok = engine.arm(cmd.armEvent);
        break;
      default:
        ok = false;
        break;
    }
  }
  char buf[proto::kMaxMessageLen + 1];
  sendMessage(buf, proto::formatAck(buf, sizeof(buf), cmd.id, ok));
}

// ---------------------------------------------------------------------------
// BLE callbacks (run in the Bluefruit task — keep them short)
// ---------------------------------------------------------------------------
void onConnect(uint16_t connHandle) {
  (void)connHandle;
  Serial.println("BLE_CONNECTED");
}

void onDisconnect(uint16_t connHandle, uint8_t reason) {
  (void)connHandle;
  Serial.print("BLE_DISCONNECTED,");
  Serial.println(reason, HEX);
  disconnectedFlag = true;
}

void onEventCccd(uint16_t connHandle, BLECharacteristic* chr, uint16_t value) {
  (void)connHandle;
  (void)chr;
  if (value & BLE_GATT_HVX_NOTIFICATION) statusDue = true;  // "S on connect"
}

void onCommandWrite(uint16_t connHandle, BLECharacteristic* chr, uint8_t* data, uint16_t len) {
  (void)connHandle;
  (void)chr;
  const uint8_t head = queueHead;
  const uint8_t next = static_cast<uint8_t>((head + 1) % kQueueSize);
  if (next == queueTail) {
    queueDrops = queueDrops + 1;
    return;
  }
  if (len > proto::kMaxCommandLen) {
    strcpy(commandQueue[head], "!");  // too long: parser rejects it -> A,0,ERR
  } else {
    memcpy(commandQueue[head], data, len);
    commandQueue[head][len] = '\0';
  }
  __sync_synchronize();
  queueHead = next;
}

void onAudioWrite(uint16_t connHandle, BLECharacteristic* chr, uint8_t* data, uint16_t len) {
  (void)connHandle;
  (void)chr;
  if (!batteryWasLow) speaker.packet(data, len);
}

void setupBle() {
  Bluefruit.autoConnLed(false);  // the onboard LED mirrors the strip instead
  Bluefruit.configPrphBandwidth(BANDWIDTH_MAX);  // long packets for speech
  Bluefruit.begin(1, 0);
  Bluefruit.setTxPower(4);
  Bluefruit.setName(SB_BALL_NAME);
  Bluefruit.Periph.setConnectCallback(onConnect);
  Bluefruit.Periph.setDisconnectCallback(onDisconnect);

  wirelessUpdate.begin();  // must be the first service
  ballService.begin();

  eventChar.setProperties(CHR_PROPS_READ | CHR_PROPS_NOTIFY);
  eventChar.setPermission(SECMODE_OPEN, SECMODE_NO_ACCESS);
  eventChar.setMaxLen(proto::kMaxMessageLen);
  eventChar.setCccdWriteCallback(onEventCccd);
  eventChar.begin();

  commandChar.setProperties(CHR_PROPS_WRITE | CHR_PROPS_WRITE_WO_RESP);
  commandChar.setPermission(SECMODE_NO_ACCESS, SECMODE_OPEN);
  commandChar.setMaxLen(proto::kMaxCommandLen);
  commandChar.setWriteCallback(onCommandWrite);
  commandChar.begin();

  audioChar.setProperties(CHR_PROPS_WRITE_WO_RESP);
  audioChar.setPermission(SECMODE_NO_ACCESS, SECMODE_OPEN);
  audioChar.setMaxLen(sound::kMaxPacket);
  audioChar.setWriteCallback(onAudioWrite);
  audioChar.begin();

  Bluefruit.Advertising.addFlags(BLE_GAP_ADV_FLAGS_LE_ONLY_GENERAL_DISC_MODE);
  Bluefruit.Advertising.addTxPower();
  Bluefruit.Advertising.addService(ballService);
  Bluefruit.ScanResponse.addName();
  Bluefruit.Advertising.restartOnDisconnect(true);
  Bluefruit.Advertising.setInterval(32, 244);
  Bluefruit.Advertising.setFastTimeout(30);
  Bluefruit.Advertising.start(0);
}

// ---------------------------------------------------------------------------
// IMU
// ---------------------------------------------------------------------------
bool readImu(motion::ImuSample& s, uint32_t now) {
  uint8_t raw[12];
  // OUTX_L_G .. OUTZ_H_XL in one burst: gyro x,y,z then accel x,y,z.
  if (imu.readRegisterRegion(raw, LSM6DS3_ACC_GYRO_OUTX_L_G, sizeof(raw)) != IMU_SUCCESS) {
    ++imuErrors;
    return false;
  }
  int16_t v[6];
  for (int i = 0; i < 6; ++i) {
    v[i] = static_cast<int16_t>(raw[2 * i] | (raw[2 * i + 1] << 8));
  }
  s.tMs = now;
  s.gx = imu.calcGyro(v[0]);
  s.gy = imu.calcGyro(v[1]);
  s.gz = imu.calcGyro(v[2]);
  s.ax = imu.calcAccel(v[3]);
  s.ay = imu.calcAccel(v[4]);
  s.az = imu.calcAccel(v[5]);
  return true;
}

void streamRaw(const motion::ImuSample& s) {
#if SB_STREAM_RAW
  // Same columns as SmartBallPhase1IMU -> tools/capture_imu.py
  Serial.print(s.tMs);
  Serial.print(',');
  Serial.print(s.ax, 4);
  Serial.print(',');
  Serial.print(s.ay, 4);
  Serial.print(',');
  Serial.print(s.az, 4);
  Serial.print(',');
  Serial.print(s.gx, 3);
  Serial.print(',');
  Serial.print(s.gy, 3);
  Serial.print(',');
  Serial.print(s.gz, 3);
  Serial.print(',');
  Serial.println(sqrtf(s.ax * s.ax + s.ay * s.ay + s.az * s.az), 4);
#else
  (void)s;
#endif
}

// ---------------------------------------------------------------------------
// Serial command input (bench test without BLE)
// ---------------------------------------------------------------------------
void pollSerial(uint32_t now) {
  static char line[proto::kMaxCommandLen + 2];
  static uint8_t len = 0;
  static bool overflow = false;
  while (Serial.available() > 0) {
    const char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      if (len > 0 || overflow) {
        line[len] = '\0';
        if (overflow) line[0] = '!';
        handleCommand(line, now);
      }
      len = 0;
      overflow = false;
    } else if (len < proto::kMaxCommandLen) {
      line[len++] = c;
    } else {
      overflow = true;
    }
  }
}

// ---------------------------------------------------------------------------
void setup() {
  Serial.begin(115200);
  const uint32_t waitStartedAt = millis();
  while (!Serial && millis() - waitStartedAt < 2000) {
    delay(10);
  }

  bootId = randomBootId();
  speaker.begin();
  setupCharger();
  setupBattery();
  updateBattery(millis());
  feedback.begin();

  imu.settings.accelRange = cfg::kAccelRangeG;
  imu.settings.gyroRange = cfg::kGyroRangeDps;
  imuOk = (imu.begin() == 0);
  if (!imuOk) Serial.println("IMU initialization failed — running without motion events");

  setupBle();

  Serial.print("SmartBall Phase4 fw ");
  Serial.print(SB_FW_VERSION);
  Serial.print(" boot ");
  Serial.print(bootId, HEX);
  Serial.print(" haptic ");
  Serial.println(feedback.hapticPresent() ? "DRV2605L" : "none (onboard LED blink)");
  Serial.print("BLE_ADVERTISING,");
  Serial.println(SB_BALL_NAME);
#if SB_STREAM_RAW
  Serial.println("timestamp_ms,ax_g,ay_g,az_g,gx_dps,gy_dps,gz_dps,magnitude_g");
#endif
  lastSampleAt = millis();
}

void loop() {
  const uint32_t now = millis();

  pollSerial(now);

  while (queueTail != queueHead) {
    const uint8_t tail = queueTail;
    char line[proto::kMaxCommandLen + 1];
    memcpy(line, commandQueue[tail], sizeof(line));
    __sync_synchronize();
    queueTail = static_cast<uint8_t>((tail + 1) % kQueueSize);
    handleCommand(line, now);
  }
  if (queueDrops > 0) {
    Serial.print("CMD_QUEUE_DROPS,");
    Serial.println(queueDrops);
    queueDrops = 0;
  }

  if (disconnectedFlag) {
    disconnectedFlag = false;
    speaker.stop();
    feedback.allOff();  // nobody is driving the game any more
  }

  const uint32_t period = mode == proto::Mode::Game ? cfg::kSamplePeriodMs : cfg::kIdleSamplePeriodMs;
  if (imuOk && now - lastSampleAt >= period) {
    // Fixed-rate schedule; resync if we fell more than one period behind.
    lastSampleAt = (now - lastSampleAt >= 2 * period) ? now : lastSampleAt + period;
    motion::ImuSample sample;
    if (readImu(sample, now)) {
      streamRaw(sample);
      if (mode == proto::Mode::Game) {
        motion::EventList events;
        engine.update(sample, events);
        for (int i = 0; i < events.count; ++i) sendEvent(events.items[i], now);
      } else {
        engine.calibrateOnly(sample);
      }
    }
  }

  updateBattery(now);
  updatePower(now);
  feedback.update(now);
  speaker.update(now);

  if (statusDue) {
    statusDue = false;
    sendStatus(now);
  } else if (Bluefruit.connected() && now - lastStatusAt >= cfg::kStatusPeriodMs) {
    sendStatus(now);
  }

  // Yield 1 ms to the BLE/USB tasks (FreeRTOS). Patterns and detectors are
  // millis()-based, so this never stretches an LED step or a vibration.
  delay(1);
}
