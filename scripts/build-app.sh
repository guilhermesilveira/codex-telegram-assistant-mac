#!/bin/zsh
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_config="${1:-release}"

cd "$project_dir"
bin_dir="$project_dir/.build/direct/$build_config"
mkdir -p "$bin_dir"
optimization=()
if [[ "$build_config" == "release" ]]; then
  optimization=(-O -whole-module-optimization)
fi
swiftc \
  -target "$(uname -m)-apple-macosx14.0" \
  -swift-version 5 \
  -parse-as-library \
  -module-name CodexTelegramAssistant \
  "${optimization[@]}" \
  "$project_dir"/Sources/CodexTelegramAssistant/*.swift \
  -o "$bin_dir/CodexTelegramAssistant" \
  -framework AppKit \
  -framework SwiftUI \
  -framework Security \
  -framework Speech \
  -framework ServiceManagement
output_dir="$project_dir/dist"
app_dir="$output_dir/Assistente Codex Telegram.app"

rm -rf "$app_dir"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$bin_dir/CodexTelegramAssistant" "$app_dir/Contents/MacOS/CodexTelegramAssistant"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
codesign --force --deep --sign - "$app_dir"

echo "$app_dir"
