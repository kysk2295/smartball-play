// BLE protocol v1 (docs/spec/README.md §1): command parser and message
// formatters. Pure C++ — compiled both in the sketch and in host tests.
#pragma once

#include <stddef.h>
#include <stdint.h>

namespace proto {

constexpr size_t kMaxMessageLen = 20;   // every ball -> app message
// Commands are accepted up to 32 bytes: "C,999,LED,255,255,255" is 21 bytes,
// one over the spec limit (see README "열린 문제").
constexpr size_t kMaxCommandLen = 32;

enum class EventKind : uint8_t { None, Shk, Mov, Stp, Sbr, Spn, Imp, Thr };
enum class CommandType : uint8_t { Invalid, Led, Vib, Pattern, Mode, Arm, Beep };
enum class Pattern : uint8_t { None, Ok, Fail, Tick, Boom, Go, Capture };
enum class Mode : uint8_t { Game, Idle };

// One motion event. Meaning of a/b per kind:
//   SHK a = intensity in hundredths (0..100)
//   MOV -
//   STP a = quiet ms
//   SBR a = held ms
//   SPN a = max rpm, b = whole turns
//   IMP a = peak g in tenths (20 = 2.0 g)
//   THR a = free-fall ms
struct MotionEvent {
  EventKind kind = EventKind::None;
  uint32_t a = 0;
  uint32_t b = 0;
};

struct Command {
  CommandType type = CommandType::Invalid;
  int id = 0;  // 1..999; 0 when the id itself could not be read
  uint8_t r = 0, g = 0, b = 0;
  uint16_t vibMs = 0;
  uint16_t beepHz = 0, beepMs = 0;
  Pattern pattern = Pattern::None;
  Mode mode = Mode::Game;
  EventKind armEvent = EventKind::None;
};

// Parses "C,<id>,<VERB>,..." (trailing CR/LF/spaces ignored).
// Returns true for a valid command. On false, out.id still holds the id when
// it was readable, so the caller can answer A,<id>,ERR.
bool parseCommand(const char* line, Command& out);

// All formatters write a NUL-terminated string and return its length, or -1
// if it would not fit in min(cap-1, kMaxMessageLen).
int formatEvent(char* buf, size_t cap, uint16_t seq, const MotionEvent& ev);
int formatAck(char* buf, size_t cap, int id, bool ok);
// power: 0 = no 5 V, 1 = charging, 2 = 5 V but not charging (Battery.h Power).
int formatStatus(char* buf, size_t cap, uint16_t boot, const char* fw, int batt, int power);

const char* eventName(EventKind kind);       // "SHK", ...; "" for None
EventKind eventFromName(const char* name);   // None if unknown

}  // namespace proto
