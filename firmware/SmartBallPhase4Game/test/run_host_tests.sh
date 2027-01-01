#!/bin/sh
# Builds and runs the host unit tests for Protocol.*, Motion.*, SoundStream.* and Battery.* (no board needed).
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="${TMPDIR:-/tmp}/smartball_host_test"
c++ -std=c++11 -Wall -Wextra -Werror -O1 -o "$out" \
  "$here/host_test.cpp" "$here/../Protocol.cpp" "$here/../Motion.cpp" "$here/../SoundStream.cpp" "$here/../Battery.cpp"
"$out"
