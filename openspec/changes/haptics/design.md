# Design: haptics

## Context
Source: `source-2026-12-09.md` in this change, the owner's text of 9 December. iOS mutes haptics while recording unless the app allows them. `VoAI-core` v1.0.0 has no haptic functions; its change `haptic-cues` adds the vocabulary and the two functions. The web app gets no haptics.

## Design decisions

### D1. Core Haptics, allowed during recording (Agreed)
`setAllowHapticsAndSystemSoundsDuringRecording(true) ; CHHapticEngine`
Without it iOS silences every cue while listening.

### D2. The core says when, the app says how (Agreed)
`core: ports.haptic(cue), ports.stopHaptics()`
Cues that follow from an answer or instruction are decided once for iOS and Android. Needs `haptic-cues` released first.

### D3. Aim cues are decided on the phone (Proposed)
`cue = f(tilt, strip box, glare)`
They follow the sensors many times a second.

### D4. The motor never overlaps; the microphone may stay open while the app speaks (Proposed)
`motor XOR (mic opening | speaker)`
The source says microphone and speaker never run together, which would end interrupting by voice.

## High-level architecture flow
```
core: haptic(cue) ----\
                       +--> CueScheduler (120 ms, 150 ms) --> Core Haptics
camera, motion sensor -/            ^
                          voice and microphone report to it
```

## Low-level component design
- `Cues`: one pattern per name.
- `CueScheduler`: the only caller of the haptic engine; it knows when the app speaks and listens.
- `AimGuide`: motion sensor and camera signals to cue names.

## Data contracts
The cue names and patterns are the vocabulary in `VoAI-core`, change `haptic-cues`. This app fires the sensor and microphone cues from it: listening on and off, tilted, centred, captured and working.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
- Which aim signals the app can detect (strip position, glare). Each cue ships only once its signal exists.
- Whether "listening starts" and "stops" cues are wanted when the app listens all the time.

## Risks
- Vibration strength differs between phones; the patterns need trying with blind users.
