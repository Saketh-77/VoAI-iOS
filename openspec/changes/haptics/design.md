# Design: haptics

## Context
Source: `source-2026-12-09.md` in this change, the owner's text of 9 December. iOS mutes haptics while recording unless the app allows them. `VoAI-core` 1.3.0 is used: `haptic-cues` added the vocabulary and the two functions, `longer-warning-buzz` lengthened the warnings. The web app gets no haptics.

## Design decisions

### D1. Core Haptics, allowed during recording (Agreed)
`setAllowHapticsAndSystemSoundsDuringRecording(true) ; CHHapticEngine`
Without it iOS silences every cue while listening.

### D2. The core says when, the app says how (Agreed)
`core: ports.haptic(cue), ports.stopHaptics()`
Cues that follow from an answer or instruction are decided once for iOS and Android. Needs `haptic-cues` released first.

### D3. Aim cues are decided on the phone (Agreed)
`cue = f(tilt, strip box, glare)`
They follow the sensors many times a second.

### D4. The motor never overlaps; the microphone may stay open while the app speaks (Agreed)
`motor XOR (mic opening | speaker)`
The source says microphone and speaker never run together, which would end interrupting by voice.

### D5. Tilt counts only when the phone faces down (Agreed)
`tilted = 15° < angle from flat ≤ 45°`
A strip on a table is photographed with the phone flat; a strip in the hand with the phone upright, which is never a fault.

### D6. The printed text stands for the strip (Agreed)
`box = union of the text lines found on the phone (fast recognition)`
It gives centre and size. Glare and the wrong side are not detected.

### D7. Aiming comes before the photo, and is bounded (Agreed)
`wait for speech to end; repeat cue until centred for 0.5 s or 6 s pass; photo; captured; working while reading`
"Reading the label…" is said after the photo, so it does not silence the aim cues. Only the first photo on a camera screen is aimed, and nothing on a phone that cannot vibrate. Shortened from 1 s and 10 s on 2026-12-13: first reads spent the full 10 s aiming. After 2.5 s with no text the core's hint is spoken once.

### D8. Spoken directions and zoom while aiming (Agreed)
`box small & not zoomed -> zoom 0.4/size (max 2x) ; direction(box) changed & 1.5 s since last -> say aim.<dir> ; centred after a direction -> say aim.steady ; after photo -> zoom 1`
Asked for by the owner on 2026-12-13, on top of the vibration, which stays. Directions are for the medicine, as the core's guidance gives them; "up" means toward the top of the screen, which is unclear with the phone held flat and is to be tried by hand.

### D9. A strip cut off by the window (Agreed)
`text box within 2% of an edge -> not centred ; say aim.<away from edge> + arrow over camera ; still cut 3 s later -> photo now`
Asked for by the owner on 2026-12-13, add-only: the arrow shows every spoken direction, and the reading after the photo is unchanged, so a strip that never fits is answered with what was read. Off both sides means "back".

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
None. Agreed on 12 December 2026: tilt and the text box are detected, glare is not; the listening cues are kept.

## Risks
- Vibration strength differs between phones; the patterns need trying with blind users.
- Aiming adds 1 to 10 seconds to each photo; a strip face with no print gives no cue and waits the full 10.
