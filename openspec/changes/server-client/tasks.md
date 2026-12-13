# Tasks

## 1. Build
- [ ] 1.1 [Requirement: Address and token from the build] Read the configuration files into the app. Verify: "One place", "Token kept out", "Not in a shipped build", "Not configured".
- [x] 1.2 [Requirement: Calls follow contract version 1] Write the client for the routes and the speech stream, tested against recorded replies. Verify: "Token sent", "Unknown field", "At start", "Missed at start".
- [ ] 1.3 [Requirement: Every failure has a fallback] Add the time limits and fallbacks to every call. Verify: "Offline", "Refused", "Slow".

Still open:
- 1.1: reading the two values and "nothing is called" are built and tested. Passing them in through Info.plist, and saying that the app is not set up, need the app target.
- 1.3: the time limits and the kinds of failure are built and tested. Saying so to the user needs the app, and "not set up" and "cannot sign in" need sentences in `VoAI-core`, which has none. Reading on the device needs `camera-and-reading`.
