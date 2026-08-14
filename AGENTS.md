# Project instructions

- Keep Telegram bot tokens and Codex authentication outside the repository.
- Preserve the authorization boundary: reject unknown Telegram users and non-private chats before downloading attachments or invoking Codex.
- Never execute Telegram message text directly in a shell. Pass it to Codex through stdin.
- Keep Codex on permission profiles; do not add `--sandbox`, `--add-dir`, or any bypass flag to the bot runner.
- Use a sanitized child environment that never contains the Telegram bot token.
- Any new filesystem access must be represented in the per-user grants and enforced by the generated Codex permission profile.
- Run `./scripts/test-direct.sh` and `./scripts/build-app.sh` before publishing. Also run `swift test` when a complete Xcode/Swift Package Manager installation is available.
