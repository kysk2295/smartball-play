#include "Protocol.h"

#include <stdio.h>
#include <string.h>

#include "Config.h"

namespace proto {
namespace {

constexpr int kMaxTokens = 7;

// Strict unsigned decimal: digits only, 1..5 chars, value <= maxValue.
bool parseUint(const char* text, long maxValue, long& out) {
  if (text == nullptr || *text == '\0') return false;
  long value = 0;
  int digits = 0;
  for (const char* p = text; *p; ++p) {
    if (*p < '0' || *p > '9') return false;
    if (++digits > 5) return false;
    value = value * 10 + (*p - '0');
  }
  if (value > maxValue) return false;
  out = value;
  return true;
}

bool parseByte(const char* text, uint8_t& out) {
  long v = 0;
  if (!parseUint(text, 255, v)) return false;
  out = static_cast<uint8_t>(v);
  return true;
}

Pattern patternFromName(const char* name) {
  if (strcmp(name, "OK") == 0) return Pattern::Ok;
  if (strcmp(name, "FAIL") == 0) return Pattern::Fail;
  if (strcmp(name, "TICK") == 0) return Pattern::Tick;
  if (strcmp(name, "BOOM") == 0) return Pattern::Boom;
  if (strcmp(name, "GO") == 0) return Pattern::Go;
  if (strcmp(name, "CAPTURE") == 0) return Pattern::Capture;
  return Pattern::None;
}

int finish(char* buf, size_t cap, int written) {
  if (written < 0) return -1;
  const size_t limit = cap - 1 < kMaxMessageLen ? cap - 1 : kMaxMessageLen;
  if (static_cast<size_t>(written) > limit) {
    buf[0] = '\0';
    return -1;
  }
  return written;
}

uint32_t clampU(uint32_t v, uint32_t maxValue) { return v > maxValue ? maxValue : v; }

}  // namespace

const char* eventName(EventKind kind) {
  switch (kind) {
    case EventKind::Shk: return "SHK";
    case EventKind::Mov: return "MOV";
    case EventKind::Stp: return "STP";
    case EventKind::Sbr: return "SBR";
    case EventKind::Spn: return "SPN";
    case EventKind::Imp: return "IMP";
    case EventKind::Thr: return "THR";
    default: return "";
  }
}

EventKind eventFromName(const char* name) {
  static const EventKind kAll[] = {EventKind::Shk, EventKind::Mov, EventKind::Stp,
                                   EventKind::Sbr, EventKind::Spn, EventKind::Imp,
                                   EventKind::Thr};
  for (EventKind k : kAll) {
    if (strcmp(name, eventName(k)) == 0) return k;
  }
  return EventKind::None;
}

bool parseCommand(const char* line, Command& out) {
  out = Command();
  if (line == nullptr) return false;

  char work[kMaxCommandLen + 1];
  size_t len = strlen(line);
  while (len > 0 && (line[len - 1] == '\r' || line[len - 1] == '\n' ||
                     line[len - 1] == ' ' || line[len - 1] == '\0')) {
    --len;
  }
  if (len == 0 || len > kMaxCommandLen) return false;
  memcpy(work, line, len);
  work[len] = '\0';

  // Split on ','. Empty fields stay empty strings (and then fail to parse).
  char* tokens[kMaxTokens];
  int count = 0;
  char* start = work;
  for (char* p = work;; ++p) {
    if (*p == ',' || *p == '\0') {
      const bool end = (*p == '\0');
      if (count == kMaxTokens) return false;
      *p = '\0';
      tokens[count++] = start;
      if (end) break;
      start = p + 1;
    }
  }

  if (count < 3 || strcmp(tokens[0], "C") != 0) return false;
  long id = 0;
  if (!parseUint(tokens[1], 99, id) || id < 1) return false;
  out.id = static_cast<int>(id);

  const char* verb = tokens[2];
  if (strcmp(verb, "LED") == 0) {
    if (count != 6) return false;
    if (!parseByte(tokens[3], out.r) || !parseByte(tokens[4], out.g) ||
        !parseByte(tokens[5], out.b)) {
      return false;
    }
    out.type = CommandType::Led;
    return true;
  }
  if (strcmp(verb, "VIB") == 0) {
    long ms = 0;
    if (count != 4 || !parseUint(tokens[3], cfg::kVibMaxMs, ms)) return false;
    out.vibMs = static_cast<uint16_t>(ms);
    out.type = CommandType::Vib;
    return true;
  }
  if (strcmp(verb, "BEEP") == 0) {
    long hz = 0, ms = 0;
    if (count != 5 || !parseUint(tokens[3], cfg::kBeepMaxHz, hz) || hz < cfg::kBeepMinHz ||
        !parseUint(tokens[4], cfg::kBeepMaxMs, ms) || ms < 1) {
      return false;
    }
    out.beepHz = static_cast<uint16_t>(hz);
    out.beepMs = static_cast<uint16_t>(ms);
    out.type = CommandType::Beep;
    return true;
  }
  if (strcmp(verb, "PAT") == 0) {
    if (count != 4) return false;
    out.pattern = patternFromName(tokens[3]);
    if (out.pattern == Pattern::None) return false;
    out.type = CommandType::Pattern;
    return true;
  }
  if (strcmp(verb, "MODE") == 0) {
    if (count != 4) return false;
    if (strcmp(tokens[3], "GAME") == 0) {
      out.mode = Mode::Game;
    } else if (strcmp(tokens[3], "IDLE") == 0) {
      out.mode = Mode::Idle;
    } else {
      return false;
    }
    out.type = CommandType::Mode;
    return true;
  }
  if (strcmp(verb, "ARM") == 0) {
    if (count != 4) return false;
    out.armEvent = eventFromName(tokens[3]);
    if (out.armEvent == EventKind::None) return false;
    out.type = CommandType::Arm;
    return true;
  }
  return false;
}

int formatEvent(char* buf, size_t cap, uint16_t seq, const MotionEvent& ev) {
  if (buf == nullptr || cap == 0) return -1;
  const unsigned s = seq;
  int n = -1;
  switch (ev.kind) {
    case EventKind::Shk: {
      const uint32_t v = clampU(ev.a, 100);
      n = snprintf(buf, cap, "E,%u,SHK,%lu.%02lu", s, (unsigned long)(v / 100),
                   (unsigned long)(v % 100));
      break;
    }
    case EventKind::Mov:
      n = snprintf(buf, cap, "E,%u,MOV", s);
      break;
    case EventKind::Stp:
    case EventKind::Sbr:
    case EventKind::Thr:
      // "E,65535,XXX," is 12 bytes -> 8 digits left.
      n = snprintf(buf, cap, "E,%u,%s,%lu", s, eventName(ev.kind),
                   (unsigned long)clampU(ev.a, 99999999UL));
      break;
    case EventKind::Spn:
      n = snprintf(buf, cap, "E,%u,SPN,%lu,%lu", s, (unsigned long)clampU(ev.a, 999),
                   (unsigned long)clampU(ev.b, 9999));
      break;
    case EventKind::Imp: {
      const uint32_t v = clampU(ev.a, 9999);
      n = snprintf(buf, cap, "E,%u,IMP,%lu.%lu", s, (unsigned long)(v / 10),
                   (unsigned long)(v % 10));
      break;
    }
    default:
      buf[0] = '\0';
      return -1;
  }
  return finish(buf, cap, n);
}

int formatAck(char* buf, size_t cap, int id, bool ok) {
  if (buf == nullptr || cap == 0) return -1;
  if (id < 0 || id > 999) id = 0;
  return finish(buf, cap, snprintf(buf, cap, "A,%d,%s", id, ok ? "OK" : "ERR"));
}

int formatStatus(char* buf, size_t cap, uint16_t boot, const char* fw, int batt, int power) {
  if (buf == nullptr || cap == 0) return -1;
  if (batt < -1 || batt > 100) batt = -1;
  return finish(buf, cap, snprintf(buf, cap, "S,%04X,%s,%d,%d", (unsigned)boot, fw, batt, power));
}

}  // namespace proto
