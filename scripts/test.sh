#!/bin/sh
# Runs the tests. With only the command line tools (no Xcode), Swift has to be told where Testing lives.
set -e
cd "$(dirname "$0")/.."
T=/Library/Developer/CommandLineTools/Library/Developer
if [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ]; then
  exec swift test -Xswiftc -F -Xswiftc $T/Frameworks -Xlinker -F -Xlinker $T/Frameworks \
    -Xlinker -rpath -Xlinker $T/Frameworks -Xlinker -rpath -Xlinker $T/usr/lib "$@"
fi
exec swift test "$@"
