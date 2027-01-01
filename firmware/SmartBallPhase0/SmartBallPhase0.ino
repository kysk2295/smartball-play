#include <Adafruit_TinyUSB.h>

void setup() {
  Serial.begin(115200);

  const unsigned long serialWaitStartedAt = millis();
  while (!Serial && millis() - serialWaitStartedAt < 5000) {
    delay(10);
  }

  Serial.println("SmartBall Ready");
}

void loop() {
  Serial.println("SmartBall Ready");
  delay(2000);
}
