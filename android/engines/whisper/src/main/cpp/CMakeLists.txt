# whisper.cpp from a pinned release, checked by hash. It is downloaded at build time only: the app never fetches code.
# Its own ggml is linked in statically and hidden, so llama's ggml, in the other library, cannot clash with it.
cmake_minimum_required(VERSION 3.22)
project(meetlaud_whisper C CXX)

include(FetchContent)
# One local patch, applied after the hash check: when Whisper detects the language, the transcription that follows
# reuses the encoding it made instead of running the encoder again on the same 30 seconds. Same text, about a third
# less time in automatic language mode, where every piece is detected on its own (see reuse-encoder.patch).
FetchContent_Declare(whisper
    URL https://github.com/ggml-org/whisper.cpp/archive/refs/tags/v1.9.5.tar.gz
    URL_HASH SHA256=ff1a9053feb509ff9d7729703355541ae9690073a6b1c40eb692c962e0dc1720
    PATCH_COMMAND patch -p1 --forward --input ${CMAKE_CURRENT_LIST_DIR}/reuse-encoder.patch)

set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
# ggml's own thread pool: OpenMP would need libomp.so, which Android does not ship.
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_CPU_KLEIDIAI OFF CACHE BOOL "" FORCE)
# Plain ARMv8: phones still sold with Cortex-A73 and A53 cores (Snapdragon 680) have no dot product or fp16
# instructions, and would crash on them.
set(GGML_CPU_ARM_ARCH "armv8-a" CACHE STRING "" FORCE)
# No network inside the library, ever: model files arrive only through ModelDelivery.
set(WHISPER_CURL OFF CACHE BOOL "" FORCE)
set(WHISPER_SDL2 OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
FetchContent_MakeAvailable(whisper)

add_library(meetlaud_whisper SHARED whisper_jni.cpp)
target_link_libraries(meetlaud_whisper PRIVATE whisper log)
target_compile_options(meetlaud_whisper PRIVATE -O3 -fvisibility=hidden -fvisibility-inlines-hidden)
target_link_options(meetlaud_whisper PRIVATE -Wl,--exclude-libs,ALL -Wl,--gc-sections -Wl,-z,max-page-size=16384)
