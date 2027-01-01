// Host unit tests for the pure-logic tabs (Protocol.*, Motion.*, SoundStream.*).
// Run: firmware/SmartBallPhase4Game/test/run_host_tests.sh
// (arduino-cli ignores this folder: only the sketch root and src/ are built.)

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <algorithm>
#include <vector>

#include "../Battery.h"
#include "../Config.h"
#include "../Motion.h"
#include "../Protocol.h"
#include "../SoundStream.h"

using proto::EventKind;

static int failures = 0;
static int checks = 0;

#define CHECK(cond)                                                     \
  do {                                                                  \
    ++checks;                                                           \
    if (!(cond)) {                                                      \
      ++failures;                                                       \
      printf("  FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond);          \
    }                                                                   \
  } while (0)

#define CHECK_STR(actual, expected)                                               \
  do {                                                                            \
    ++checks;                                                                     \
    if (strcmp((actual), (expected)) != 0) {                                      \
      ++failures;                                                                 \
      printf("  FAIL %s:%d  got \"%s\" want \"%s\"\n", __FILE__, __LINE__, (actual), \
             (expected));                                                         \
    }                                                                             \
  } while (0)

// ---------------------------------------------------------------------------
// Protocol
// ---------------------------------------------------------------------------
static void testParser() {
  printf("parser\n");
  proto::Command c;

  CHECK(proto::parseCommand("C,1,LED,255,0,128", c));
  CHECK(c.type == proto::CommandType::Led && c.id == 1 && c.r == 255 && c.g == 0 && c.b == 128);

  CHECK(proto::parseCommand("C,99,LED,255,255,255", c));  // 20 bytes, the longest command
  CHECK(c.id == 99);
  CHECK(!proto::parseCommand("C,100,LED,0,0,0", c));       // ids are 1-99 (spec v1)

  CHECK(proto::parseCommand("C,7,VIB,2000\r\n", c));
  CHECK(c.type == proto::CommandType::Vib && c.vibMs == 2000 && c.id == 7);
  CHECK(proto::parseCommand("C,7,VIB,0", c) && c.vibMs == 0);

  CHECK(proto::parseCommand("C,12,PAT,CAPTURE", c));
  CHECK(c.type == proto::CommandType::Pattern && c.pattern == proto::Pattern::Capture);
  const char* pats[] = {"OK", "FAIL", "TICK", "BOOM", "GO"};
  for (const char* p : pats) {
    char line[32];
    snprintf(line, sizeof(line), "C,3,PAT,%s", p);
    CHECK(proto::parseCommand(line, c));
  }

  CHECK(proto::parseCommand("C,5,MODE,IDLE", c) && c.mode == proto::Mode::Idle);
  CHECK(proto::parseCommand("C,5,MODE,GAME", c) && c.mode == proto::Mode::Game);
  CHECK(proto::parseCommand("C,6,ARM,SBR", c) && c.armEvent == EventKind::Sbr);
  CHECK(proto::parseCommand("C,6,ARM,SPN", c) && c.armEvent == EventKind::Spn);

  // Errors: id must still be reported when readable.
  CHECK(!proto::parseCommand("C,42,LED,256,0,0", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,LED,1,2", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,LED,1,2,3,4", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,LED,-1,2,3", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,LED,,2,3", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,VIB,2001", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,VIB,1e3", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,PAT,PARTY", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,MODE,SLEEP", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,ARM,XYZ", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,DANCE", c) && c.id == 42);
  CHECK(!proto::parseCommand("C,42,led,1,2,3", c) && c.id == 42);  // case-sensitive
  CHECK(!proto::parseCommand("C,0,VIB,10", c) && c.id == 0);
  CHECK(!proto::parseCommand("C,1000,VIB,10", c) && c.id == 0);
  CHECK(!proto::parseCommand("C,abc,VIB,10", c) && c.id == 0);
  CHECK(!proto::parseCommand("X,1,VIB,10", c) && c.id == 0);
  CHECK(!proto::parseCommand("", c));
  CHECK(!proto::parseCommand("C", c));
  CHECK(!proto::parseCommand("C,1,LED,1,2,3,4,5,6,7,8,9", c));  // too many fields
  CHECK(!proto::parseCommand("C,1,LED,000000000000000000000000001,0,0", c));  // > 32 bytes
}

static void testFormatter() {
  printf("formatter\n");
  char buf[64];
  proto::MotionEvent ev;

  ev.kind = EventKind::Shk; ev.a = 82;
  CHECK(proto::formatEvent(buf, sizeof(buf), 1, ev) == 12); CHECK_STR(buf, "E,1,SHK,0.82");
  ev.a = 100;
  proto::formatEvent(buf, sizeof(buf), 2, ev); CHECK_STR(buf, "E,2,SHK,1.00");
  ev.a = 7;
  proto::formatEvent(buf, sizeof(buf), 2, ev); CHECK_STR(buf, "E,2,SHK,0.07");
  ev.kind = EventKind::Mov;
  proto::formatEvent(buf, sizeof(buf), 3, ev); CHECK_STR(buf, "E,3,MOV");
  ev.kind = EventKind::Stp; ev.a = 700;
  proto::formatEvent(buf, sizeof(buf), 4, ev); CHECK_STR(buf, "E,4,STP,700");
  ev.kind = EventKind::Sbr; ev.a = 4321;
  proto::formatEvent(buf, sizeof(buf), 5, ev); CHECK_STR(buf, "E,5,SBR,4321");
  ev.kind = EventKind::Spn; ev.a = 212; ev.b = 37;
  proto::formatEvent(buf, sizeof(buf), 6, ev); CHECK_STR(buf, "E,6,SPN,212,37");
  ev.kind = EventKind::Imp; ev.a = 24;
  proto::formatEvent(buf, sizeof(buf), 7, ev); CHECK_STR(buf, "E,7,IMP,2.4");
  ev.a = 160;
  proto::formatEvent(buf, sizeof(buf), 7, ev); CHECK_STR(buf, "E,7,IMP,16.0");
  ev.kind = EventKind::Thr; ev.a = 180;
  proto::formatEvent(buf, sizeof(buf), 8, ev); CHECK_STR(buf, "E,8,THR,180");

  // Worst cases must stay <= 20 bytes (values are clamped).
  const uint32_t huge = 0xFFFFFFFFu;
  const EventKind all[] = {EventKind::Shk, EventKind::Mov, EventKind::Stp, EventKind::Sbr,
                           EventKind::Spn, EventKind::Imp, EventKind::Thr};
  for (EventKind k : all) {
    ev.kind = k; ev.a = huge; ev.b = huge;
    const int n = proto::formatEvent(buf, sizeof(buf), 65535, ev);
    CHECK(n > 0 && n <= 20 && (int)strlen(buf) == n);
  }
  ev.kind = EventKind::Spn; ev.a = huge; ev.b = huge;
  proto::formatEvent(buf, sizeof(buf), 65535, ev); CHECK_STR(buf, "E,65535,SPN,999,9999");
  ev.kind = EventKind::Stp;
  proto::formatEvent(buf, sizeof(buf), 65535, ev); CHECK_STR(buf, "E,65535,STP,99999999");

  // Exactly-21-byte buffer still OK, smaller buffer -> -1.
  char small[8];
  ev.kind = EventKind::Stp; ev.a = 700;
  CHECK(proto::formatEvent(small, sizeof(small), 4, ev) == -1);

  CHECK(proto::formatAck(buf, sizeof(buf), 12, true) == 7); CHECK_STR(buf, "A,12,OK");
  proto::formatAck(buf, sizeof(buf), 999, false); CHECK_STR(buf, "A,999,ERR");
  proto::formatAck(buf, sizeof(buf), 0, false); CHECK_STR(buf, "A,0,ERR");

  proto::formatStatus(buf, sizeof(buf), 0x0A1B, SB_FW_VERSION, -1, 0); CHECK_STR(buf, "S,0A1B,4.2.0,-1,0");
  CHECK(proto::formatStatus(buf, sizeof(buf), 0xFFFF, SB_FW_VERSION, 100, 2) == 18);
  CHECK(proto::formatStatus(buf, sizeof(buf), 0xFFFF, "12345678", 100, 2) == -1);  // fw too long
}

// ---------------------------------------------------------------------------
// Motion (synthetic 100 Hz samples)
// ---------------------------------------------------------------------------
struct Sim {
  motion::MotionEngine engine;
  uint32_t t = 1000;
  std::vector<proto::MotionEvent> events;
  std::vector<uint32_t> times;
  float gxBias = 2.5f;  // realistic zero-rate offset

  // Small deterministic noise.
  uint32_t rng = 12345;
  float noise(float amp) {
    rng = rng * 1103515245u + 12345u;
    return amp * (((rng >> 16) & 0x7FFF) / 16383.5f - 1.0f);
  }

  void step(float ax, float ay, float az, float gx, float gy, float gz, float n = 1.0f) {
    motion::ImuSample s;
    s.tMs = t;
    s.ax = ax + noise(0.004f * n);
    s.ay = ay + noise(0.004f * n);
    s.az = az + noise(0.004f * n);
    s.gx = gx + gxBias + noise(0.3f * n);
    s.gy = gy + noise(0.3f * n);
    s.gz = gz + noise(0.3f * n);
    motion::EventList out;
    engine.update(s, out);
    for (int i = 0; i < out.count; ++i) {
      events.push_back(out.items[i]);
      times.push_back(t);
    }
    t += cfg::kSamplePeriodMs;
  }
  void still(uint32_t ms) { for (uint32_t e = 0; e < ms; e += 10) step(0, 0, 1, 0, 0, 0); }
  int count(EventKind k) const {
    int n = 0;
    for (auto& e : events) n += (e.kind == k);
    return n;
  }
  const proto::MotionEvent* first(EventKind k) const {
    for (auto& e : events) if (e.kind == k) return &e;
    return nullptr;
  }
  void clear() { events.clear(); times.clear(); }
};

static void testBiasAndQuiet() {
  printf("bias + quiet\n");
  Sim sim;
  sim.still(3000);
  CHECK(sim.events.empty());
  CHECK(sim.engine.bias().calibrated());
  CHECK(fabsf(sim.engine.bias().bx - 2.5f) < 0.2f);
}

static void testMoveStop() {
  printf("MOV/STP\n");
  Sim sim;
  sim.still(1500);
  // 30 ms bump: too short for MOV.
  for (int i = 0; i < 3; ++i) sim.step(0, 0, 1.3f, 100, 0, 0);
  sim.still(1000);
  CHECK(sim.count(EventKind::Mov) == 0);

  for (int cycle = 0; cycle < 3; ++cycle) {
    for (int i = 0; i < 50; ++i) sim.step(0, 0, 1, 100, 0, 0);  // roll 500 ms
    sim.still(1500);
  }
  CHECK(sim.count(EventKind::Mov) == 3);
  CHECK(sim.count(EventKind::Stp) == 3);
  // Strict alternation MOV, STP, MOV, STP...
  bool alternating = true;
  EventKind expect = EventKind::Mov;
  for (auto& e : sim.events) {
    if (e.kind != EventKind::Mov && e.kind != EventKind::Stp) continue;
    alternating = alternating && e.kind == expect;
    expect = expect == EventKind::Mov ? EventKind::Stp : EventKind::Mov;
  }
  CHECK(alternating);
  const proto::MotionEvent* stp = sim.first(EventKind::Stp);
  CHECK(stp && stp->a >= cfg::kStopQuietMs && stp->a < cfg::kStopQuietMs + 20);

  // Rolling with short pauses (< kStopQuietMs) must not produce STP.
  sim.clear();
  for (int k = 0; k < 5; ++k) {
    for (int i = 0; i < 30; ++i) sim.step(0, 0, 1, 200, 0, 0);
    sim.still(300);
  }
  CHECK(sim.count(EventKind::Mov) == 1);
  CHECK(sim.count(EventKind::Stp) == 0);
  sim.still(1000);
  CHECK(sim.count(EventKind::Stp) == 1);
}

static void testStillBreak() {
  printf("SBR\n");
  Sim sim;
  sim.still(1500);  // calibrate
  // Not armed: wobble, no SBR.
  for (int i = 0; i < 20; ++i) sim.step(0, 0, 1, 50, 0, 0);
  sim.still(500);
  CHECK(sim.count(EventKind::Sbr) == 0);

  sim.clear();
  sim.engine.arm(EventKind::Sbr);
  CHECK(sim.engine.sbrArmed());
  const uint32_t holdStart = sim.t;
  // Hold 2 s with tremor inside the tolerance (gyro +-5 dps, accel 0.02 g).
  for (int i = 0; i < 200; ++i) {
    const float w = (i % 2) ? 5.0f : -5.0f;
    sim.step(0.02f * (i % 2), 0, 1, w, 0, 0);
  }
  CHECK(sim.count(EventKind::Sbr) == 0);
  // Break.
  for (int i = 0; i < 5; ++i) sim.step(0, 0, 1, 60, 0, 0);
  CHECK(sim.count(EventKind::Sbr) == 1);
  const proto::MotionEvent* e = sim.first(EventKind::Sbr);
  CHECK(e && e->a >= 1990 && e->a <= 2020);
  (void)holdStart;
  CHECK(!sim.engine.sbrArmed());
  // One-shot: further movement gives nothing.
  for (int i = 0; i < 20; ++i) sim.step(0, 0, 1, 60, 0, 0);
  CHECK(sim.count(EventKind::Sbr) == 1);

  // Slow tilt drift (2 deg over 2 s) is forgiven; a 0.1 g jolt is not.
  sim.clear();
  sim.still(1000);
  sim.engine.arm(EventKind::Sbr);
  for (int i = 0; i < 200; ++i) {
    const float a = (2.0f * 3.14159f / 180.0f) * i / 200.0f;
    sim.step(sinf(a), 0, cosf(a), 1.0f, 0, 0);
  }
  CHECK(sim.count(EventKind::Sbr) == 0);
  sim.step(0.2f, 0, 1.0f, 0, 0, 0);  // > 3x tolerance = instant break
  CHECK(sim.count(EventKind::Sbr) == 1);

  // Moving when armed: hold only starts once still.
  sim.clear();
  sim.engine.arm(EventKind::Sbr);
  for (int i = 0; i < 100; ++i) sim.step(0, 0, 1, 200, 0, 0);
  CHECK(sim.count(EventKind::Sbr) == 0);
  sim.still(1000);
  for (int i = 0; i < 5; ++i) sim.step(0, 0, 1, 60, 0, 0);
  e = sim.first(EventKind::Sbr);
  CHECK(e && e->a >= 990 && e->a <= 1020);
}

static void testSpin() {
  printf("SPN\n");
  Sim sim;
  sim.still(1500);
  // Not armed: nothing.
  for (int i = 0; i < 100; ++i) sim.step(0, 0, 1, 0, 0, 1200);
  sim.still(1000);
  CHECK(sim.count(EventKind::Spn) == 0);

  sim.clear();
  sim.engine.arm(EventKind::Spn);
  // False start: 300 ms at 300 dps = 0.25 turn.
  for (int i = 0; i < 30; ++i) sim.step(0, 0, 1, 0, 0, 300);
  sim.still(1000);
  CHECK(sim.count(EventKind::Spn) == 0);
  CHECK(sim.engine.spnArmed());

  // Real spin: 1200 dps (200 rpm) for 3.05 s about a tilted axis = 10.2 turns -> 10.
  const float k = 1200.0f / sqrtf(2.0f);
  for (int i = 0; i < 305; ++i) sim.step(0, 0, 1, k, 0, k);
  sim.still(1000);
  CHECK(sim.count(EventKind::Spn) == 1);
  const proto::MotionEvent* e = sim.first(EventKind::Spn);
  CHECK(e && e->a >= 199 && e->a <= 201);
  CHECK(e && e->b == 10);
  if (e) printf("  spin rpm=%u turns=%u\n", (unsigned)e->a, (unsigned)e->b);
  CHECK(!sim.engine.spnArmed());
}

static void testImpact() {
  printf("IMP\n");
  Sim sim;
  sim.still(1500);
  sim.step(0, 0, 2.6f, 0, 0, 0);
  sim.step(0, 0, 3.1f, 0, 0, 0);
  sim.step(0, 0, 1.2f, 0, 0, 0);
  CHECK(sim.count(EventKind::Imp) == 1);
  const proto::MotionEvent* e = sim.first(EventKind::Imp);
  CHECK(e && e->a == 31);
  // Bounce 100 ms later: refractory.
  sim.still(100);
  sim.step(0, 0, 2.5f, 0, 0, 0);
  sim.step(0, 0, 1.0f, 0, 0, 0);
  CHECK(sim.count(EventKind::Imp) == 1);
  // Later hit counts again; small bump (1.3 g, under the 1.5 g threshold) never.
  sim.still(500);
  sim.step(0, 0, 1.3f, 0, 0, 0);
  sim.still(500);
  sim.step(0, 0, 4.0f, 0, 0, 0);
  sim.step(0, 0, 1.0f, 0, 0, 0);
  CHECK(sim.count(EventKind::Imp) == 2);
  // Long press above threshold: reported after kImpactWindowMs, once.
  sim.still(500);
  for (int i = 0; i < 30; ++i) sim.step(0, 0, 2.2f, 0, 0, 0);
  CHECK(sim.count(EventKind::Imp) == 3);
}

static void testFreeFall() {
  printf("THR\n");
  Sim sim;
  sim.still(1500);
  for (int i = 0; i < 5; ++i) sim.step(0, 0, 0.05f, 0, 0, 0);  // 50 ms: too short
  sim.still(500);
  CHECK(sim.count(EventKind::Thr) == 0);
  for (int i = 0; i < 25; ++i) sim.step(0, 0, 0.05f, 0, 0, 0);  // 250 ms flight
  sim.step(0, 0, 3.0f, 0, 0, 0);                                   // catch
  CHECK(sim.count(EventKind::Thr) == 1);
  const proto::MotionEvent* e = sim.first(EventKind::Thr);
  CHECK(e && e->a == 250);
  // A throw is also movement and an impact.
  CHECK(sim.count(EventKind::Mov) == 1);
}

static void testShake() {
  printf("SHK\n");
  Sim sim;
  sim.still(1500);
  // Vigorous shake for 3 s: gyro flips +-300 dps every 50 ms, accel swings 1.5 g.
  for (int i = 0; i < 300; ++i) {
    const bool up = (i / 5) % 2 == 0;
    sim.step(0, 0, up ? 1.5f : 0.4f, up ? 300.0f : -300.0f, 0, 0);
  }
  sim.still(1500);
  const int n = sim.count(EventKind::Shk);
  printf("  shakes in 3 s: %d first=%u\n", n, sim.first(EventKind::Shk) ? (unsigned)sim.first(EventKind::Shk)->a : 0u);
  CHECK(n >= 2 && n <= 3);  // 1 s cooldown + 1.5 s max lock
  const proto::MotionEvent* e = sim.first(EventKind::Shk);
  CHECK(e && e->a >= 74 && e->a <= 76);  // ~300/400 (raw gyro incl. 2.5 dps bias)
  // Spaced at least kCooldownMs apart.
  uint32_t prev = 0;
  bool spaced = true;
  for (size_t i = 0; i < sim.events.size(); ++i) {
    if (sim.events[i].kind != EventKind::Shk) continue;
    if (prev && sim.times[i] - prev < cfg::kCooldownMs) spaced = false;
    prev = sim.times[i];
  }
  CHECK(spaced);
  // Holding still never shakes.
  sim.clear();
  sim.still(3000);
  CHECK(sim.count(EventKind::Shk) == 0);
}

static std::vector<uint8_t> audioPacket(uint8_t seq, size_t bytes) {
  std::vector<uint8_t> p = {sound::kPktData, seq, 0, 0, 40};
  for (size_t i = 0; i < bytes; ++i) p.push_back(i & 1 ? 0xF7 : 0x7F);
  return p;
}

static int loudest(const std::vector<int16_t>& v) {
  int m = 0;
  for (size_t i = 0; i < v.size(); ++i) m = std::max(m, std::abs(static_cast<int>(v[i])));
  return m;
}

void testSound() {
  proto::Command c;
  CHECK(proto::parseCommand("C,9,BEEP,1500,300", c) && c.type == proto::CommandType::Beep);
  CHECK(c.beepHz == 1500 && c.beepMs == 300);
  CHECK(!proto::parseCommand("C,9,BEEP,100,300", c));
  CHECK(!proto::parseCommand("C,9,BEEP,1500,2001", c));
  CHECK(!proto::parseCommand("C,9,BEEP,1500", c));

  // Same vector as the app's test/ball_voice_test.dart, so both sides agree.
  const uint8_t bytes[] = {0x77, 0x77, 0x77, 0x77, 0x35, 0x90, 0xDA, 0x8E};
  const int want[] = {11, 41, 104, 240, 533, 1164, 2521, 5431, 10004, 14264, 14817, 13308, 11021, 6448, -1466, -2544};
  int pred = 0, index = 0;
  for (int i = 0; i < 16; ++i) {
    CHECK(sound::decodeNibble(i & 1 ? bytes[i / 2] >> 4 : bytes[i / 2] & 15, pred, index) == want[i]);
  }

  static sound::Stream s(16129.0f);
  std::vector<int16_t> out(256);
  s.render(out.data(), 256);
  CHECK(!s.busy() && loudest(out) == 0);

  s.beep(1500, 100, 0.15f);
  CHECK(s.busy());
  int peak = 0, buffers = 0;
  while (s.busy() && buffers < 100) {
    s.render(out.data(), 256);
    peak = std::max(peak, loudest(out));
    ++buffers;
  }
  CHECK(buffers == 7 && peak > 4500 && peak < 5000);

  const uint8_t start = sound::kPktStart, end = sound::kPktEnd;
  auto send = [&](int from, int to) {
    for (int i = from; i < to; ++i) {
      const std::vector<uint8_t> p = audioPacket(static_cast<uint8_t>(i), 128);  // 256 samples
      CHECK(s.push(p.data(), p.size()));
    }
  };
  // Waits for the prebuffer, then plays exactly what was sent.
  s.push(&start, 1);
  s.render(out.data(), 256);
  send(0, sound::kPrebufferSlots - 1);
  s.render(out.data(), 256);
  CHECK(loudest(out) == 0 && s.busy());
  send(sound::kPrebufferSlots - 1, 20);
  s.push(&end, 1);
  buffers = 0;
  while (s.busy() && buffers < 100) {
    s.render(out.data(), 256);
    ++buffers;
  }
  CHECK(s.peak() > 1000);
  CHECK(buffers == 21 && s.gaps() == 0 && s.underruns() == 0 && s.received() == 20);

  // A lost packet is counted, a dry buffer waits, a new start drops the old speech.
  s.push(&start, 1);
  send(0, 5);
  send(6, 14);
  for (int i = 0; i < 14; ++i) s.render(out.data(), 256);
  CHECK(s.gaps() == 1 && s.underruns() == 1 && s.busy());
  send(14, 40);
  s.push(&start, 1);
  s.push(&end, 1);
  s.render(out.data(), 256);
  s.render(out.data(), 256);
  CHECK(!s.busy());

  // Full buffer: extra packets are refused, bad ones too.
  s.push(&start, 1);
  send(0, sound::kSlots - 1);
  std::vector<uint8_t> p = audioPacket(0, 128);
  CHECK(!s.push(p.data(), p.size()) && s.dropped() == 1);
  p[4] = 89;
  CHECK(!s.push(p.data(), p.size()));
  CHECK(!s.push(p.data(), 0) && !s.push(p.data(), 4) && !s.push(p.data(), 183));
  s.clear();
  CHECK(!s.busy());
}

void testBattery() {
  auto hold = [](Battery& b, int mv, int readings) {
    for (int i = 0; i < readings; ++i) b.add(mv);
  };
  Battery b;
  CHECK(b.percent() == -1 && !b.low());
  b.add(3800);  // the first reading counts at once
  CHECK(b.percent() == 50);
  hold(b, 4200, 1000);
  CHECK(b.percent() == 100);
  hold(b, 3710, 1000);
  CHECK(b.percent() >= 24 && b.percent() <= 25);
  hold(b, 3300, 10);  // 1 s sag from a loud sound
  CHECK(!b.low());
  hold(b, 3510, 1000);
  CHECK(!b.low() && b.percent() == cfg::kBatteryLowPercent + 1);
  hold(b, 3480, 1000);
  CHECK(b.low() && b.percent() <= cfg::kBatteryLowPercent);
  hold(b, 3620, 1000);  // rebounds with the light off: stay low
  CHECK(b.low() && b.percent() == cfg::kBatteryLowPercent);
  hold(b, 3700, 1000);  // charged a little
  CHECK(!b.low() && b.percent() > 20);
  hold(b, 3000, 1000);
  CHECK(b.low() && b.percent() == 0);
  hold(b, 500, 1000);  // battery unplugged, USB only
  CHECK(!b.low() && b.percent() == -1);
}

void testPowerInput() {
  PowerInput p;
  CHECK(!p.update(false, false, 0) && p.state() == Power::None);
  CHECK(!p.update(true, true, 1000));                  // just put on the dock
  CHECK(!p.update(true, true, 1000 + cfg::kPowerStableMs - 1));
  CHECK(p.update(true, true, 1000 + cfg::kPowerStableMs) && p.state() == Power::Charging);
  CHECK(!p.update(true, true, 5000));                  // reported once
  CHECK(!p.update(false, false, 6000) && !p.update(true, true, 6100));  // short drop
  CHECK(!p.update(true, true, 9000) && p.state() == Power::Charging);
  CHECK(!p.update(true, false, 10000) && p.update(true, false, 11000) && p.state() == Power::Idle);
  CHECK(!p.update(false, true, 12000) && p.update(false, true, 13000) && p.state() == Power::None);
}

int main() {
  testParser();
  testFormatter();
  testBiasAndQuiet();
  testMoveStop();
  testStillBreak();
  testSpin();
  testImpact();
  testFreeFall();
  testShake();
  testSound();
  testBattery();
  testPowerInput();
  printf("\n%d checks, %d failures\n", checks, failures);
  return failures == 0 ? 0 : 1;
}
