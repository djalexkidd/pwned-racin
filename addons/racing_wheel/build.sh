#!/bin/sh
# Builds the force feedback extension. Only needs a C compiler and the kernel headers.
set -e
cd "$(dirname "$0")"
mkdir -p bin
"${CC:-cc}" -std=gnu11 -O2 -Wall -Wextra -Wno-cast-function-type -fPIC -shared -pthread -fvisibility=hidden \
	src/racing_wheel.c -o "bin/libracing_wheel.linux.$(uname -m).so" -lm
echo "Built addons/racing_wheel/bin/libracing_wheel.linux.$(uname -m).so"
