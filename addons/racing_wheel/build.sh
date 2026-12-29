#!/bin/sh
# Builds the force feedback extension. Only needs a C compiler and the kernel headers.
#   build.sh           for this Linux machine
#   build.sh windows   the x86_64 DLL, with MinGW-w64. Without it, Zig does too:
#                      WINDOWS_CC="zig cc -target x86_64-windows-gnu" build.sh windows
set -e
cd "$(dirname "$0")"
mkdir -p bin
FLAGS="-std=gnu11 -O2 -Wall -Wextra -Wno-cast-function-type -shared"
if [ "$1" = windows ]; then
	OUT=bin/racing_wheel.windows.x86_64.dll
	# Unquoted: WINDOWS_CC may hold arguments.
	${WINDOWS_CC:-x86_64-w64-mingw32-gcc} $FLAGS -s src/racing_wheel.c -o "$OUT" -lhid -lsetupapi -ldinput8 -luser32
	rm -f bin/racing_wheel.lib # Import library left by Zig, of no use.
else
	OUT="bin/libracing_wheel.linux.$(uname -m).so"
	"${CC:-cc}" $FLAGS -fPIC -pthread -fvisibility=hidden src/racing_wheel.c -o "$OUT" -lm
fi
echo "Built addons/racing_wheel/$OUT"
