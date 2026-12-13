#!/bin/sh
# Compiles the real Metal shader source as C++ against a CPU shim and tests the maths.
# Works on macOS or Linux with clang++. Usage: sh Verification/run_shader_tests.sh
set -e
here="$(cd "$(dirname "$0")" && pwd)"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
clang++ -std=c++17 -O1 -x c++ -Wno-unknown-attributes \
    -I "$here/shim" -I "$here/../App/Shaders" \
    "$here/shader_tests.cpp" -o "$build/shader_tests"
"$build/shader_tests"
