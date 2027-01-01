#include <Adafruit_TinyUSB.h>
#include <bluefruit.h>
#include <LSM6DS3.h>
#include <Wire.h>
#include <math.h>

LSM6DS3 imu(I2C_MODE, 0x6A);

const uint8_t kSmartBallServiceUuid[] = {
    0xF0, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12,
    0x78, 0x56, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12,
};

const uint8_t kSmartBallEventUuid[] = {
    0xF1, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12,
    0x78, 0x56, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12,
};

BLEService smartBallService(kSmartBallServiceUuid);
BLECharacteristic smartBallEvent(kSmartBallEventUuid);

constexpr float kAccelDeltaThresholdG = 0.25f;
constexpr float kGyroMagnitudeThresholdDps = 150.0f;
constexpr float kReversalGyroThresholdDps = 180.0f;
constexpr float kReversalCosineThreshold = -0.6f;
constexpr float kRearmAccelDeltaThresholdG = 0.20f;
constexpr float kRearmGyroThresholdDps = 80.0f;
constexpr unsigned long kDetectionWindowMs = 800;
constexpr unsigned long kCooldownMs = 1000;
constexpr unsigned long kRearmQuietMs = 100;
// Continuous shaking never goes quiet, so re-arm anyway after this lock time.
constexpr unsigned long kMaxLockMs = 1500;
constexpr unsigned int kRequiredSpikes = 2;

unsigned long detectionWindowStartedAt = 0;
unsigned long lastShakeAt = 0;
unsigned long previousHighRotationAt = 0;
unsigned long reversalWindowStartedAt = 0;
unsigned long quietStartedAt = 0;
unsigned int spikeCount = 0;
unsigned int reversalCount = 0;
unsigned long eventSequence = 0;
float previousHighGx = 0.0f;
float previousHighGy = 0.0f;
float previousHighGz = 0.0f;
float previousHighGyroMagnitude = 0.0f;
bool shakeArmed = true;

void startAdvertising();

void connectCallback(uint16_t connectionHandle) {
  BLEConnection* connection = Bluefruit.Connection(connectionHandle);
  char peerName[32] = {0};
  connection->getPeerName(peerName, sizeof(peerName));
  Serial.print("BLE_CONNECTED,");
  Serial.println(peerName);
}

void disconnectCallback(uint16_t connectionHandle, uint8_t reason) {
  (void)connectionHandle;
  Serial.print("BLE_DISCONNECTED,");
  Serial.println(reason);
}

void setupBle() {
  Bluefruit.begin(1, 0);
  Bluefruit.setTxPower(4);
  Bluefruit.setName("SmartBall-V1");
  Bluefruit.Periph.setConnectCallback(connectCallback);
  Bluefruit.Periph.setDisconnectCallback(disconnectCallback);

  smartBallService.begin();

  smartBallEvent.setProperties(CHR_PROPS_READ | CHR_PROPS_NOTIFY);
  smartBallEvent.setPermission(SECMODE_OPEN, SECMODE_NO_ACCESS);
  smartBallEvent.setMaxLen(20);
  smartBallEvent.begin();
  smartBallEvent.write("READY", 5);

  startAdvertising();
}

void startAdvertising() {
  Bluefruit.Advertising.addFlags(BLE_GAP_ADV_FLAGS_LE_ONLY_GENERAL_DISC_MODE);
  Bluefruit.Advertising.addTxPower();
  Bluefruit.Advertising.addService(smartBallService);
  Bluefruit.ScanResponse.addName();
  Bluefruit.Advertising.restartOnDisconnect(true);
  Bluefruit.Advertising.setInterval(32, 244);
  Bluefruit.Advertising.setFastTimeout(30);
  Bluefruit.Advertising.start(0);
}

void emitShake(unsigned long now, float intensity) {
  const float normalizedIntensity = fmin(1.0f, intensity);

  Serial.print("EVENT,SHAKE,");
  Serial.print(now);
  Serial.print(',');
  Serial.println(normalizedIntensity, 3);

  eventSequence += 1;
  char payload[20];
  const int payloadLength = snprintf(
      payload,
      sizeof(payload),
      "SHK,%lu,%.2f",
      eventSequence,
      normalizedIntensity);

  if (Bluefruit.connected() && payloadLength > 0) {
    const bool notified = smartBallEvent.notify(
        reinterpret_cast<uint8_t*>(payload),
        static_cast<uint16_t>(payloadLength));
    Serial.println(notified ? "BLE_NOTIFY,OK" : "BLE_NOTIFY,FAILED");
  }

  lastShakeAt = now;
  shakeArmed = false;
  quietStartedAt = 0;
  spikeCount = 0;
  reversalCount = 0;
  previousHighRotationAt = 0;
}

void setup() {
  Serial.begin(115200);

  const unsigned long serialWaitStartedAt = millis();
  while (!Serial && millis() - serialWaitStartedAt < 5000) {
    delay(10);
  }

  if (imu.begin() != 0) {
    Serial.println("IMU initialization failed");
    while (true) {
      delay(1000);
    }
  }

  setupBle();
  Serial.println("SmartBall BLE v0.2 / SHAKE v0.6 Ready");
  Serial.println("BLE_ADVERTISING,SmartBall-V1");
}

void loop() {
  const unsigned long now = millis();
  const float ax = imu.readFloatAccelX();
  const float ay = imu.readFloatAccelY();
  const float az = imu.readFloatAccelZ();
  const float gx = imu.readFloatGyroX();
  const float gy = imu.readFloatGyroY();
  const float gz = imu.readFloatGyroZ();
  const float magnitude = sqrt(ax * ax + ay * ay + az * az);
  const float accelDelta = fabs(magnitude - 1.0f);
  const float gyroMagnitude = sqrt(gx * gx + gy * gy + gz * gz);

  if (!shakeArmed) {
    const bool isQuiet = accelDelta <= kRearmAccelDeltaThresholdG &&
                         gyroMagnitude <= kRearmGyroThresholdDps;
    const bool lockExpired = now - lastShakeAt >= kMaxLockMs;
    if (lockExpired) {
      shakeArmed = true;
      quietStartedAt = 0;
      spikeCount = 0;
      reversalCount = 0;
      previousHighRotationAt = 0;
    } else if (isQuiet) {
      if (quietStartedAt == 0) {
        quietStartedAt = now;
      } else if (now - quietStartedAt >= kRearmQuietMs) {
        shakeArmed = true;
        quietStartedAt = 0;
        spikeCount = 0;
        reversalCount = 0;
        previousHighRotationAt = 0;
      }
    } else {
      quietStartedAt = 0;
    }
  }

  const bool cooldownFinished = lastShakeAt == 0 || now - lastShakeAt >= kCooldownMs;
  const bool detectionAllowed = shakeArmed && cooldownFinished;
  const bool isSpike = accelDelta >= kAccelDeltaThresholdG &&
                       gyroMagnitude >= kGyroMagnitudeThresholdDps;

  if (detectionAllowed && isSpike) {
    if (spikeCount == 0 || now - detectionWindowStartedAt > kDetectionWindowMs) {
      detectionWindowStartedAt = now;
      spikeCount = 1;
    } else {
      spikeCount += 1;
    }

    if (spikeCount >= kRequiredSpikes) {
      const float accelIntensity = accelDelta / 1.5f;
      const float gyroIntensity = gyroMagnitude / 400.0f;
      emitShake(now, fmax(accelIntensity, gyroIntensity));
    }
  } else if (spikeCount > 0 && now - detectionWindowStartedAt > kDetectionWindowMs) {
    spikeCount = 0;
  }

  const bool reversalCooldownFinished = detectionAllowed;
  if (reversalCooldownFinished && gyroMagnitude >= kReversalGyroThresholdDps) {
    if (previousHighRotationAt > 0 &&
        now - previousHighRotationAt <= kDetectionWindowMs) {
      const float dotProduct = gx * previousHighGx + gy * previousHighGy +
                               gz * previousHighGz;
      const float denominator = gyroMagnitude * previousHighGyroMagnitude;
      const float directionCosine = denominator > 0.0f ? dotProduct / denominator : 1.0f;

      if (directionCosine <= kReversalCosineThreshold) {
        if (reversalCount == 0 ||
            now - reversalWindowStartedAt > kDetectionWindowMs) {
          reversalWindowStartedAt = now;
          reversalCount = 1;
        } else {
          reversalCount += 1;
        }

        if (reversalCount >= 2) {
          emitShake(now, gyroMagnitude / 400.0f);
        }
      }
    }

    if (lastShakeAt != now) {
      previousHighRotationAt = now;
      previousHighGx = gx;
      previousHighGy = gy;
      previousHighGz = gz;
      previousHighGyroMagnitude = gyroMagnitude;
    }
  } else if (previousHighRotationAt > 0 &&
             now - previousHighRotationAt > kDetectionWindowMs) {
    previousHighRotationAt = 0;
    reversalCount = 0;
  }

  delay(50);
}
