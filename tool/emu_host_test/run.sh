#!/bin/sh
# Builds and runs the headless libretro host test. Needs g++ and a host build of a libretro core.
set -e
D=$(dirname "$0"); S=$D/../../android/app/src/main/cpp
g++ -std=c++17 -O1 -I"$S" "$D/host_test.cpp" "$S/retro_host.cpp" -ldl -lpthread -o /tmp/emu_host_test
mkdir -p "$3"; /tmp/emu_host_test "$1" "$2" "$3"
