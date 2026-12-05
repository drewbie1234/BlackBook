cmake_minimum_required(VERSION 3.18)
project(bbemu CXX)
# Generic libretro host + Android glue. Cores are separate prebuilt .so files in jniLibs (see docs/emulation.md).
add_library(bbemu SHARED retro_host.cpp jni_bridge.cpp)
set_target_properties(bbemu PROPERTIES CXX_STANDARD 17)
target_link_libraries(bbemu android log dl)
target_link_options(bbemu PRIVATE "-Wl,-z,max-page-size=16384")
