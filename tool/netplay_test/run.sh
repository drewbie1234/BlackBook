#!/bin/sh
# v2.22 netplay test: ./run.sh <snes_core.so> <md_core.so> [gba_core.so]
set -e
D=$(cd "$(dirname "$0")" && pwd); S=$D/../../android/app/src/main/cpp
g++ -std=c++17 -O1 -fPIC -shared -I"$S" "$S/retro_host.cpp" -ldl -lpthread -o /tmp/np_host.so
g++ -std=c++17 -O1 "$D/np_test.cpp" -ldl -lpthread -o /tmp/np_test
python3 "$D/make_roms.py" /tmp
NP_INPUT_ROM=1 /tmp/np_test /tmp/np_host.so "$1" /tmp/np_snes.sfc SNES
/tmp/np_test /tmp/np_host.so "$2" /tmp/np_md.bin "Mega Drive"
[ -n "$3" ] && /tmp/np_test /tmp/np_host.so "$3" /tmp/np_psx.exe PlayStation
