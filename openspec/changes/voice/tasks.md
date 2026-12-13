# Tasks

## 1. Build
- [ ] 1.1 [Requirement: Listens and passes on what was said] Add the audio capture and speech stream. Verify: "At launch", "Greeting", "Microphone not ready", "Wait traced", "A question", "Voice input unavailable", "No permission".
- [ ] 1.2 [Requirement: Speaks exactly what the core says] Add playback of `/api/tts` with the device voice as fallback. Verify: "Server voice", "No server voice", "Loud enough", "Full voice".
- [ ] 1.3 [Requirement: Stops when the user speaks] Add echo cancellation, the stop on speech and the core's echo check. Verify: "Barge-in", "Another question", "Own voice".
- [ ] 1.4 [Requirement: Listens while on screen] Add the stop rules and the resume action. Verify: "Left the screen", "Quiet", "Start again".
- [ ] 1.5 [Requirement: Keeps listening between questions] Port the web app's stream handling (`SpeechLink`) and name languages as the server does. Verify: "Next question", "Language known", "Stream drops", "Key missing", "Stopped by the system".

The code is written (`Sources/VoAIPhone`) and has run on an iPhone (2026-12-10). No task is ticked until each of its scenarios has been checked there.
