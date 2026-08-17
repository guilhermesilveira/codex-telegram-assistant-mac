#!/bin/zsh
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
test_dir="$project_dir/.build/direct-tests"
mkdir -p "$test_dir"

core_sources=(
  "$project_dir/Sources/CodexTelegramAssistant/Models.swift"
  "$project_dir/Sources/CodexTelegramAssistant/AppPaths.swift"
  "$project_dir/Sources/CodexTelegramAssistant/ConfigurationStore.swift"
  "$project_dir/Sources/CodexTelegramAssistant/LaunchAtLoginPreference.swift"
  "$project_dir/Sources/CodexTelegramAssistant/EventLogger.swift"
  "$project_dir/Sources/CodexTelegramAssistant/CodexRunner.swift"
  "$project_dir/Sources/CodexTelegramAssistant/CodexModelCatalog.swift"
  "$project_dir/Sources/CodexTelegramAssistant/ConversationStore.swift"
  "$project_dir/Sources/CodexTelegramAssistant/SpeechTranscriber.swift"
  "$project_dir/Sources/CodexTelegramAssistant/GoogleCalendarService.swift"
  "$project_dir/Sources/CodexTelegramAssistant/CalendarIntentInterpreter.swift"
)

swiftc \
  -swift-version 5 \
  -parse-as-library \
  -emit-module \
  -emit-library \
  -enable-testing \
  -module-name CodexTelegramAssistant \
  "${core_sources[@]}" \
  -framework Speech \
  -emit-module-path "$test_dir/CodexTelegramAssistant.swiftmodule" \
  -o "$test_dir/libCodexTelegramAssistant.dylib"

swiftc \
  -swift-version 5 \
  -parse-as-library \
  -D DIRECT_TEST_RUNNER \
  -I "$test_dir" \
  -L "$test_dir" \
  -lCodexTelegramAssistant \
  -Xlinker -rpath \
  -Xlinker "$test_dir" \
  "$project_dir/Tests/DirectSecurityTests.swift" \
  -o "$test_dir/SecurityTests"

"$test_dir/SecurityTests"

swiftc \
  -swift-version 5 \
  -parse-as-library \
  -I "$test_dir" \
  -L "$test_dir" \
  -lCodexTelegramAssistant \
  -Xlinker -rpath \
  -Xlinker "$test_dir" \
  "$project_dir/Tests/PermissionEnforcementProbe.swift" \
  -o "$test_dir/PermissionEnforcementProbe"

"$test_dir/PermissionEnforcementProbe"
