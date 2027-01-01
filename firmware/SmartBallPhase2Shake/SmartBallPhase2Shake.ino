#include <Adafruit_TinyUSB.h>
#include <LSM6DS3.h>
#include <Wire.h>
#include <math.h>

LSM6DS3 imu(I2C_MODE, 0x6A);

constexpr float kAccelDeltaThresholdG = 0.25f;
constexpr float kGyroMagnitudeThresholdDps = 150.0f;
constexpr float kReversalGyroThresholdDps = 180.0f;
constexpr float kReversalCosineThreshold = -0.6f;
constexpr float kRearmAccelDeltaThresholdG = 0.12f;
constexpr float kRearmGyroThresholdDps = 50.0f;
constexpr unsigned long kDetectionWindowMs = 800;
constexpr unsigned long kCooldownMs = 1000;
constexpr unsigned long kRearmQuietMs = 250;
constexpr unsigned int kRequiredSpikes = 2;

unsigned long detectionWindowStartedAt = 0;
unsigned long lastShakeAt = 0;
unsigned long previousHighRotationAt = 0;
unsigned long reversalWindowStartedAt = 0;
unsigned long quietStartedAt = 0;
unsigned int spikeCount = 0;
unsigned int reversalCount = 0;
float previousHighGx = 0.0f;
float previousHighGy = 0.0f;
float previousHighGz = 0.0f;
float previousHighGyroMagnitude = 0.0f;
bool shakeArmed = true;

void emitShake(unsigned long now, float intensity) {
  Serial.print("EVENT,SHAKE,");
  Serial.print(now);
  Serial.print(',');
  Serial.println(fmin(1.0f, intensity), 3);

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

  Serial.println("SmartBall SHAKE detector v0.5 Ready");
  Serial.println("timestamp_ms,ax_g,ay_g,az_g,gx_dps,gy_dps,gz_dps,magnitude_g");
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
    if (isQuiet) {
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
      const float intensity = fmin(1.0f, fmax(accelIntensity, gyroIntensity));
      emitShake(now, intensity);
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

  Serial.print(now);
  Serial.print(',');
  Serial.print(ax, 4);
  Serial.print(',');
  Serial.print(ay, 4);
  Serial.print(',');
  Serial.print(az, 4);
  Serial.print(',');
  Serial.print(gx, 3);
  Serial.print(',');
  Serial.print(gy, 3);
  Serial.print(',');
  Serial.print(gz, 3);
  Serial.print(',');
  Serial.println(magnitude, 4);

  delay(50);
}
