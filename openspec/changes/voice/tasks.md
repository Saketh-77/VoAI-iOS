# Tasks

## 1. Build
- [ ] 1.1 [Requirement: Listens and passes on what was said] Add the audio capture and speech stream. Verify: "A question", "Voice input unavailable", "No permission".
- [ ] 1.2 [Requirement: Speaks exactly what the core says] Add playback of `/api/tts` with the device voice as fallback. Verify: "Server voice", "No server voice".
- [ ] 1.3 [Requirement: Stops when the user speaks] Add echo cancellation, the stop on speech and the core's echo check. Verify: "Barge-in", "Own voice".
- [ ] 1.4 [Requirement: Does not listen when unused] Add the stop rules and the resume action. Verify: "Left the screen", "Quiet", "Start again".
