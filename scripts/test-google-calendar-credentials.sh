#!/bin/zsh
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
test_dir="$project_dir/.build/google-calendar-probe"
mkdir -p "$test_dir"

swiftc \
  -swift-version 5 \
  -parse-as-library \
  -emit-module \
  -emit-library \
  -enable-testing \
  -module-name CodexTelegramAssistant \
  "$project_dir/Sources/CodexTelegramAssistant/Models.swift" \
  "$project_dir/Sources/CodexTelegramAssistant/AppPaths.swift" \
  "$project_dir/Sources/CodexTelegramAssistant/GoogleCalendarService.swift" \
  -framework Security \
  -emit-module-path "$test_dir/CodexTelegramAssistant.swiftmodule" \
  -o "$test_dir/libCodexTelegramAssistant.dylib"

swiftc \
  -swift-version 5 \
  -parse-as-library \
  -I "$test_dir" \
  -L "$test_dir" \
  -lCodexTelegramAssistant \
  -framework Security \
  -Xlinker -rpath \
  -Xlinker "$test_dir" \
  "$project_dir/Tests/GoogleCalendarCredentialProbe.swift" \
  -o "$test_dir/GoogleCalendarCredentialProbe"

"$test_dir/GoogleCalendarCredentialProbe"
