#!/bin/zsh
# Run the test suite. With full Xcode `swift test` works as is; with only the Command Line Tools the
# Swift Testing framework lives outside the default search paths, so point the compiler and loader at it.
set -euo pipefail
cd "${0:A:h:h}"
CLT=/Library/Developer/CommandLineTools/Library/Developer
args=()
if [[ "$(xcode-select -p)" == /Library/Developer/CommandLineTools* && -d "$CLT/Frameworks/Testing.framework" ]]; then
  for d in "$CLT/Frameworks"; do args+=(-Xswiftc -F -Xswiftc "$d" -Xlinker -F -Xlinker "$d" -Xlinker -rpath -Xlinker "$d"); done
  args+=(-Xlinker -rpath -Xlinker "$CLT/usr/lib")
fi
exec swift test "${args[@]}" "$@"
