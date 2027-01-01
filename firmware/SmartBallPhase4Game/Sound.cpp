#include "Sound.h"

#include <initializer_list>

#include "Config.h"
#include "SoundStream.h"

namespace {

constexpr uint8_t kPinSd = D3, kPinBclk = D8, kPinLrc = D9, kPinDin = D10;
constexpr float kRate = 32e6f / 31 / 64;  // 16.13 kHz, the closest I2S gets to 16 kHz
constexpr size_t kFrames = 256;           // 16 ms per buffer

sound::Stream stream(kRate);
int16_t mono[kFrames];
int16_t tx[2][kFrames * 2];
uint8_t cur = 0;

void fill(int16_t* b) {
  stream.render(mono, kFrames);
  for (size_t i = 0; i < kFrames; ++i) b[2 * i] = b[2 * i + 1] = mono[i];
}

void pinsLow() {
  for (uint8_t p : {kPinBclk, kPinLrc, kPinDin}) {
    pinMode(p, OUTPUT);
    digitalWrite(p, LOW);
  }
}

}  // namespace

extern "C" void I2S_IRQHandler(void) {
  if (!NRF_I2S->EVENTS_TXPTRUPD) return;
  NRF_I2S->EVENTS_TXPTRUPD = 0;
  (void)NRF_I2S->EVENTS_TXPTRUPD;
  cur ^= 1;
  fill(tx[cur]);
  NRF_I2S->TXD.PTR = reinterpret_cast<uint32_t>(tx[cur]);
}

void Sound::begin() {
  pinMode(kPinSd, OUTPUT);
  digitalWrite(kPinSd, LOW);
  pinsLow();
}

void Sound::on() {
  NRF_I2S->PSEL.MCK = 0xFFFFFFFF;
  NRF_I2S->PSEL.SDIN = 0xFFFFFFFF;
  NRF_I2S->PSEL.SCK = g_ADigitalPinMap[kPinBclk];
  NRF_I2S->PSEL.LRCK = g_ADigitalPinMap[kPinLrc];
  NRF_I2S->PSEL.SDOUT = g_ADigitalPinMap[kPinDin];
  NRF_I2S->CONFIG.MODE = 0;
  NRF_I2S->CONFIG.RXEN = 0;
  NRF_I2S->CONFIG.TXEN = 1;
  NRF_I2S->CONFIG.MCKEN = 1;
  NRF_I2S->CONFIG.MCKFREQ = I2S_CONFIG_MCKFREQ_MCKFREQ_32MDIV31;
  NRF_I2S->CONFIG.RATIO = I2S_CONFIG_RATIO_RATIO_64X;
  NRF_I2S->CONFIG.SWIDTH = I2S_CONFIG_SWIDTH_SWIDTH_16Bit;
  NRF_I2S->CONFIG.ALIGN = 0;
  NRF_I2S->CONFIG.FORMAT = 0;
  NRF_I2S->CONFIG.CHANNELS = 0;
  memset(tx, 0, sizeof(tx));
  cur = 0;
  NRF_I2S->TXD.PTR = reinterpret_cast<uint32_t>(tx[0]);
  NRF_I2S->RXTXD.MAXCNT = kFrames;
  NRF_I2S->EVENTS_TXPTRUPD = 0;
  NRF_I2S->INTENSET = I2S_INTENSET_TXPTRUPD_Msk;
  NVIC_SetPriority(I2S_IRQn, 6);  // below the SoftDevice
  NVIC_ClearPendingIRQ(I2S_IRQn);
  NVIC_EnableIRQ(I2S_IRQn);
  NRF_I2S->ENABLE = 1;
  NRF_I2S->TASKS_START = 1;
  digitalWrite(kPinSd, HIGH);
  on_ = true;
  quiet_ = false;
}

void Sound::off() {
  digitalWrite(kPinSd, LOW);
  NVIC_DisableIRQ(I2S_IRQn);
  NRF_I2S->INTENCLR = I2S_INTENCLR_TXPTRUPD_Msk;
  NRF_I2S->TASKS_STOP = 1;
  delay(3);
  NRF_I2S->ENABLE = 0;
  NRF_I2S->PSEL.SCK = NRF_I2S->PSEL.LRCK = NRF_I2S->PSEL.SDOUT = 0xFFFFFFFF;
  pinsLow();
  on_ = false;
}

void Sound::update(uint32_t now) {
  if (!on_) {
    if (stream.busy()) {
      lastPacketAt_ = now;
      on();
    }
    return;
  }
  if (stream.received() != lastReceived_) {
    lastReceived_ = stream.received();
    lastPacketAt_ = now;
  }
  if (stream.busy()) {
    quiet_ = false;
    // The app went away in the middle of a sentence (buffer is at most ~6 s long).
    if (now - lastPacketAt_ > cfg::kSoundStallMs) stop();
    return;
  }
  if (!quiet_) {
    quiet_ = true;
    quietSince_ = now;
  } else if (now - quietSince_ >= cfg::kSoundTailMs) {
    off();
    if (stream.received() > 0) {
      Serial.printf("SOUND,packets=%lu,dropped=%lu,gaps=%lu,underruns=%lu,peak=%d\n",
                    (unsigned long)stream.received(), (unsigned long)stream.dropped(),
                    (unsigned long)stream.gaps(), (unsigned long)stream.underruns(),
                    stream.peak());
    }
  }
}

void Sound::stop() {
  if (on_) off();
  stream.clear();
}

void Sound::beep(uint16_t hz, uint16_t ms) { stream.beep(hz, ms, cfg::kBeepLevel); }

void Sound::packet(const uint8_t* data, uint16_t len) { stream.push(data, len); }
