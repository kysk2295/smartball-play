#include "SoundStream.h"

#include <math.h>
#include <string.h>

namespace sound {
namespace {
const int16_t kStep[89] = {
    7,     8,     9,     10,    11,    12,    13,    14,    16,    17,    19,    21,    23,
    25,    28,    31,    34,    37,    41,    45,    50,    55,    60,    66,    73,    80,
    88,    97,    107,   118,   130,   143,   157,   173,   190,   209,   230,   253,   279,
    307,   337,   371,   408,   449,   494,   544,   598,   658,   724,   796,   876,   963,
    1060,  1166,  1282,  1411,  1552,  1707,  1878,  2066,  2272,  2499,  2749,  3024,  3327,
    3660,  4026,  4428,  4871,  5358,  5894,  6484,  7132,  7845,  8630,  9493,  10442, 11487,
    12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767};
const int8_t kIndex[8] = {-1, -1, -1, -1, 2, 4, 6, 8};
constexpr float kTwoPi = 6.2831853f;
constexpr uint32_t kFade = 160;  // 10 ms beep fade in/out, no clicks
constexpr float kSpeechGain = 0.9f;
}  // namespace

int decodeNibble(uint8_t nibble, int& pred, int& index) {
  const int step = kStep[index];
  int diff = step >> 3;
  if (nibble & 1) diff += step >> 2;
  if (nibble & 2) diff += step >> 1;
  if (nibble & 4) diff += step;
  pred += (nibble & 8) ? -diff : diff;
  if (pred > 32767) pred = 32767;
  if (pred < -32768) pred = -32768;
  index += kIndex[nibble & 7];
  if (index < 0) index = 0;
  if (index > 88) index = 88;
  return pred;
}

bool Stream::push(const uint8_t* data, size_t len) {
  if (len == 0 || len > kMaxPacket) return false;
  const uint8_t type = data[0];
  if (type == kPktStart) {
    gen_ = static_cast<uint8_t>(gen_ + 1);  // older slots are skipped by the consumer
    ended_ = false;
    received_ = dropped_ = gaps_ = underruns_ = 0;
    peak_ = 0;
    return true;
  }
  if (type == kPktEnd) {
    __sync_synchronize();
    ended_ = true;
    return true;
  }
  if (type != kPktData || len <= kDataHeader || data[4] > 88) return false;
  const uint16_t head = head_;
  const uint16_t next = static_cast<uint16_t>((head + 1) % kSlots);
  if (next == tail_) {
    dropped_ = dropped_ + 1;
    return false;
  }
  slots_[head].gen = gen_;
  slots_[head].len = static_cast<uint8_t>(len);
  memcpy(slots_[head].data, data, len);
  __sync_synchronize();
  head_ = next;
  received_ = received_ + 1;
  return true;
}

void Stream::beep(uint16_t hz, uint16_t ms, float level) {
  beepStepNew_ = kTwoPi * hz / rate_;
  beepLenNew_ = static_cast<uint32_t>(rate_ * ms / 1000.0f);
  beepLevelNew_ = level * 32767.0f;
  __sync_synchronize();
  beepReq_ = static_cast<uint8_t>(beepReq_ + 1);
}

void Stream::clear() {
  tail_ = head_;
  ended_ = true;
  talking_ = playing_ = haveSeq_ = false;
  curLen_ = pos_ = 0;
  beepLeft_ = 0;
  beepSeen_ = beepReq_;
  out_ = 0;
}

bool Stream::nextPacket() {
  while (tail_ != head_) {
    const Slot& s = slots_[tail_];
    const bool fresh = s.gen == gen_;
    if (fresh) {
      curLen_ = s.len;
      memcpy(cur_, s.data, s.len);
    }
    __sync_synchronize();
    tail_ = static_cast<uint16_t>((tail_ + 1) % kSlots);
    if (!fresh) continue;
    if (haveSeq_ && cur_[1] != static_cast<uint8_t>(lastSeq_ + 1)) gaps_ = gaps_ + 1;
    lastSeq_ = cur_[1];
    haveSeq_ = true;
    pred_ = static_cast<int16_t>(cur_[2] | (cur_[3] << 8));
    index_ = cur_[4];
    pos_ = kDataHeader;
    high_ = false;
    return true;
  }
  return false;
}

int16_t Stream::speech() {
  if (playing_ && pos_ >= curLen_ && !nextPacket()) {
    playing_ = false;
    if (ended_) {
      talking_ = false;
      haveSeq_ = false;
    } else {
      underruns_ = underruns_ + 1;  // wait for the prebuffer again
    }
  }
  if (!playing_) {
    out_ *= 0.99f;
    return static_cast<int16_t>(out_);
  }
  const uint8_t byte = cur_[pos_];
  const uint8_t nibble = high_ ? byte >> 4 : byte & 0x0F;
  if (high_) ++pos_;
  high_ = !high_;
  out_ = decodeNibble(nibble, pred_, index_) * kSpeechGain;
  const int size = static_cast<int>(out_ < 0 ? -out_ : out_);
  if (size > peak_) peak_ = size;
  return static_cast<int16_t>(out_);
}

void Stream::render(int16_t* out, size_t n) {
  if (playGen_ != gen_) {  // a new speech began: forget the old one
    playGen_ = gen_;
    playing_ = haveSeq_ = false;
    talking_ = true;
    curLen_ = pos_ = 0;
  }
  if (!playing_) {
    while (tail_ != head_ && slots_[tail_].gen != gen_) {
      tail_ = static_cast<uint16_t>((tail_ + 1) % kSlots);
    }
    const bool ended = ended_;  // read before the buffer level
    __sync_synchronize();
    const uint16_t have = buffered();
    if (have >= kPrebufferSlots || (ended && have > 0)) {
      playing_ = talking_ = true;
    } else if (ended && have == 0) {
      talking_ = false;
    }
  }
  if (beepSeen_ != beepReq_) {
    beepSeen_ = beepReq_;
    beepStep_ = beepStepNew_;
    beepLevel_ = beepLevelNew_;
    beepLen_ = beepLeft_ = beepLenNew_;
    beepPhase_ = 0;
  }
  uint32_t left = beepLeft_;
  for (size_t i = 0; i < n; ++i) {
    int v = speech();
    if (left > 0) {
      const uint32_t done = beepLen_ - left;
      float env = 1.0f;
      if (done < kFade) env = static_cast<float>(done) / kFade;
      if (left < kFade) env = static_cast<float>(left) / kFade;
      v += static_cast<int>(sinf(beepPhase_) * beepLevel_ * env);
      beepPhase_ += beepStep_;
      if (beepPhase_ > kTwoPi) beepPhase_ -= kTwoPi;
      --left;
    }
    out[i] = static_cast<int16_t>(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
  }
  beepLeft_ = left;
}

}  // namespace sound
