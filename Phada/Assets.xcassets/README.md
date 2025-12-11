# iOS client (SwiftUI)

Starter SwiftUI UI for the agent: chat, plan shortcut, reminders, live logs, and settings for the API URL. Targeted for iPhone 12+ (iOS 16+).

## Features
- Chat with `/chat` (shows top context chunks).
- Quick plan via `/plan`.
- Create and list reminders via `/reminders`.
- Live logs via `/ws/logs` with fallback to `/logs`.
- Upload/list/delete PDF/EPUB/TXT via `/uploads` (single-user base collection).
- API base URL persisted in settings.

## How to run on device
1) In Xcode 15+, create a new **App** (SwiftUI, Swift) named `PhoneAgent`.
2) Replace generated files with the contents of `mobile/ios` (keep `Assets.xcassets` if you want icons).
3) Set your team and a unique bundle id to run on iPhone 12.
4) In `Settings` tab of the app, set API base URL to your machine's LAN URL, e.g. `http://192.168.0.42:8000`.
5) Ensure the agent is running (`python agent.py --port 8000`), device and host on same Wi‑Fi, then build & run.

## Notes
- WebSocket URL is derived from the base URL (http -> ws, https -> wss).
- If logs streaming fails, tap refresh to pull `/logs` once.
- No external dependencies are required.
