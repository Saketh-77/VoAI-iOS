# Tasks

## 1. Build
- [ ] 1.1 [Requirement: Vibration vocabulary] Play the core's patterns with Core Haptics. Verify: "Each cue", "Missing expiry", "Counting taps", "No vibration motor".
- [ ] 1.2 [Requirement: Never over the microphone or the voice] Add one scheduler through which every cue and sentence passes. Verify: "Before listening", "After speech", "User speaks".
- [ ] 1.3 [Requirement: Guides the aim] Drive the aim cues from the tilt sensor and the camera. Verify: "Tilted", "Held upright", "Off centre or wrong distance", "Centred", "Stuck", "Nothing found", "Spoken direction", "Locked in", "Far strip", "Cut off", "Still cut off", "Follow-up photos", "Steady ticks", "Not detected".
- [ ] 1.4 [Requirement: Marks danger and the count] Play the cues the core asks for. Verify: "Expired", "Count".

The code is written (`Sources/VoAIPhone`) and has run on an iPhone (2026-12-10). No task is ticked until each of its scenarios has been checked there.
Not written yet: 1.3, the aim cues (tilt, centred, stuck).
