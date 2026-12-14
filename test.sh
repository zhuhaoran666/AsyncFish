#!/bin/bash
set -eu
cd "$(dirname "$0")"
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
# Apple 独立命令行工具中的 Swift Testing 框架没有加入默认搜索路径。
if [[ -d "$frameworks/Testing.framework" ]]; then
  exec swift test --disable-xctest -Xswiftc -F"$frameworks" -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$frameworks/../usr/lib" "$@"
fi
exec swift test "$@"
