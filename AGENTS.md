# Project instructions

- Keep Telegram bot tokens and Codex authentication outside the repository.
- Preserve the authorization boundary: reject unknown Telegram users and non-private chats before downloading attachments or invoking Codex.
- Never execute Telegram message text directly in a shell. Pass it to Codex through stdin.
- Keep Codex on permission profiles; do not add `--sandbox`, `--add-dir`, or any bypass flag to the bot runner.
- Use a sanitized child environment that never contains the Telegram bot token.
- Any new filesystem access must be represented in the per-user grants and enforced by the generated Codex permission profile.
- Follow the native macOS interface rules in `docs/DESIGN_SYSTEM.md`. Preserve the overview-and-users information architecture, system accent colors, SF Symbols, semantic status colors, and explicit least-privilege descriptions.
- Do not install or reinstall the app unless the user explicitly asks. Building and testing the generated app bundle are separate from replacing the installed app.
- Run `./scripts/test-direct.sh` and `./scripts/build-app.sh` before publishing. Also run `swift test` when a complete Xcode/Swift Package Manager installation is available.
- Every repository change must end with an intentional commit on `main` and a push to the private `origin` repository after validation, unless the user explicitly asks not to commit or push. Never leave completed changes only in the local checkout.
