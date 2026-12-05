#!/bin/sh
# Builds the link test ROMs and runs two linked mGBA cores in one process. Needs g++ and a host build of the
# patched core (see docs/emulation.md). Usage: tool/link_test/run.sh <mgba_libretro.so>
set -e
D=$(cd "$(dirname "$0")" && pwd)
python3 "$D/make_gb_rom.py" /tmp/bblink.gb
"$D/build_gba.sh" >/dev/null && cp "$D/gba_link.gba" /tmp/gba_link.gba
g++ -std=c++17 -O1 -I"$D/../../android/app/src/main/cpp" "$D/link_test.cpp" -ldl -lpthread -o /tmp/bblink_test
/tmp/bblink_test "$1" /tmp/bblink.gb /tmp/gba_link.gba
