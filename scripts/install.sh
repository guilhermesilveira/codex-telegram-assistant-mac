#!/bin/zsh
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
source_app="$project_dir/dist/Assistente Codex Telegram.app"
install_root="$HOME/Applications"
target_app="$install_root/Assistente Codex Telegram.app"

"$project_dir/scripts/build-app.sh" release >/dev/null
mkdir -p "$install_root"
rm -rf "$target_app"
cp -R "$source_app" "$target_app"
codesign --verify --deep --strict "$target_app"

echo "$target_app"
