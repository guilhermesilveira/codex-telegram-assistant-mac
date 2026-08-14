#!/bin/zsh
set -euo pipefail

target_app="$HOME/Applications/Assistente Codex Telegram.app"

if [[ -d "$target_app" ]]; then
  trash_dir="$HOME/.Trash"
  timestamp="$(date +%Y%m%d-%H%M%S)"
  mv "$target_app" "$trash_dir/Assistente Codex Telegram-$timestamp.app"
  echo "Aplicativo movido para a Lixeira. Os dados e o token foram preservados."
else
  echo "Aplicativo não encontrado em $target_app"
fi
