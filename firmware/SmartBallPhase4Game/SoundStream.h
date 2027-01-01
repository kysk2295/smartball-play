// Sound source for the ball speaker: short beeps and speech streamed by the app.
// Pure C++ (no Arduino.h) so the host tests can run it. See README "소리".
//
// Audio packets (audio characteristic, app -> ball, write without response):
//   [0]                                   start: drop whatever was playing
//   [1][seq][pred lo][pred hi][index][..] IMA ADPCM, 16 kHz mono, low nibble first
//   [2]                                   end
// Every data packet carries its own decoder state, so a lost one is only a short gap.
#pragma once

#include <stddef.h>
#include <stdint.h>

namespace sound {

constexpr uint8_t kPktStart = 0, kPktData = 1, kPktEnd = 2;
constexpr size_t kDataHeader = 5;
constexpr size_t kMaxPacket = 182;       // iOS: MTU 185 - 3
constexpr uint16_t kSlots = 256;         // ~5.6 s of speech at 354 samples a packet
constexpr uint16_t kPrebufferSlots = 12; // ~0.27 s before speech starts

class Stream {
 public:
  explicit Stream(float sampleRate) : rate_(sampleRate) {}

  // Producer side (BLE callback). False when the packet is bad or the buffer is full.
  bool push(const uint8_t* data, size_t len);
  void beep(uint16_t hz, uint16_t ms, float level);  // loop()

  // Consumer side (I2S interrupt): n mono samples.
  void render(int16_t* out, size_t n);
  // Drops everything. Only call while render() cannot run.
  void clear();

  bool busy() const { return head_ != tail_ || beepReq_ != beepSeen_ || beepLeft_ > 0 || talking_; }
  uint32_t received() const { return received_; }
  uint32_t dropped() const { return dropped_; }
  uint32_t gaps() const { return gaps_; }
  uint32_t underruns() const { return underruns_; }
  int peak() const { return peak_; }  // loudest speech sample played, 0 = silence

 private:
  struct Slot {
    uint8_t gen, len;
    uint8_t data[kMaxPacket];
  };
  bool nextPacket();
  int16_t speech();
  uint16_t buffered() const { return static_cast<uint16_t>((head_ + kSlots - tail_) % kSlots); }

  const float rate_;
  Slot slots_[kSlots];
  volatile uint16_t head_ = 0, tail_ = 0;
  volatile uint8_t gen_ = 0;
  volatile uint32_t received_ = 0, dropped_ = 0, gaps_ = 0, underruns_ = 0;
  volatile int peak_ = 0;
  volatile bool ended_ = true;  // the end packet of the current speech has arrived
  // Consumer state
  volatile bool talking_ = false;
  bool playing_ = false;  // past the prebuffer
  uint8_t playGen_ = 0, lastSeq_ = 0;
  bool haveSeq_ = false;
  uint8_t cur_[kMaxPacket];
  size_t curLen_ = 0, pos_ = 0;
  bool high_ = false;
  int pred_ = 0, index_ = 0;
  float out_ = 0;
  // Beep
  volatile uint8_t beepReq_ = 0, beepSeen_ = 0;
  volatile float beepStepNew_ = 0, beepLevelNew_ = 0;
  volatile uint32_t beepLenNew_ = 0;
  volatile uint32_t beepLeft_ = 0;
  float beepPhase_ = 0, beepStep_ = 0, beepLevel_ = 0;
  uint32_t beepLen_ = 0;
};

int decodeNibble(uint8_t nibble, int& pred, int& index);

}  // namespace sound
