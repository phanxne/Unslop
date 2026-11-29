# Unslop project rules

## Keep FEATURES.md current

`FEATURES.md` is the single feature list and to-do list. Keep it accurate at all times:

- Whenever a feature is added, changed, removed, tested or found broken, update its row
  (status, notes, "Last updated" date) in the same change.
- Names must match the Unslop settings screen (`Sources/Settings.m`) exactly. Planned
  features use the name they will get there.
- Include functionality that is not a switch (buttons, signing/build steps, background fixes).
- Only mark something **Works** after verifying it on a signed-in device. Otherwise use
  **Untested** or **Partial** and say what is missing.
- Commit and push `FEATURES.md` with the change so GitHub stays in sync.

## Never publish personal data

The repository is public. Nothing from the developer's Viber account or devices may appear in
commits, commit messages, code, comments, docs, issues, PRs or screenshots:

- phone numbers, emails, display names, profile photos
- contacts, chat, group, channel or community names, message contents
- device UDIDs, Apple team IDs, signing identity names, provisioning profiles, API keys

Describe test results generically ("verified on a signed-in device"), never with real chats,
names or numbers. Before every commit or push, scan the diff and the commit message for these.
Screenshots for docs must come from an empty or test state with nothing personal visible.
