# Tasks

Before any code: the owner agrees the Proposed decisions and O1, the tag `pre-obstacle-alerts-<date>` is cut on main, and the VoAI-core release with `obstacle-alerts` is pinned. Existing tests and the existing phone checks must pass unchanged. No task is ticked until each of its scenarios has been checked on the iPhone 15. Phase 1 runs on the phone and needs no server; phase 2 comes after phase 1 is tried with users.

## 1. Phase 1: live detection on the phone
- [ ] 1.1 [Requirement: Path screen on the phone] Add `PathScreen`, its buttons and VoiceOver labels, and the idle-timer rule. Verify: "Drawn from the View", "Buttons", "Opened from the landing screen", "Screen stays on", "Other screens unchanged".
- [ ] 1.2 [Requirement: Camera reads live on the path screen] Add `PathWatcher`, active on the path screen only. Verify: "Live", "Asked", "Leaving the screen", "Stale picture", "Medicine camera untouched".
- [ ] 1.3 [Requirement: Held upright] Add `Pose` from gravity and proximity. Verify: "Upright", "Pointing down", "Covered", "Corrected".
- [ ] 1.4 [Requirement: Torch in the dark] Add the brightness and torch rule to `PathWatcher`. Verify: "Dark street", "No flicker", "Still dark", "Screen left".
- [ ] 1.5 [Requirement: Models on the phone] Add `scripts/fetch-models.sh` with a pinned checksum and `PathDetector`. Verify: "Offline", "No frame leaves", "Model missing".
- [ ] 1.6 [Requirement: Hazards in the walking corridor] Add `PathGeometry` corridor, floor-contact distance, plane and free side, with unit tests on synthetic frames, then a measured walk; depth-only scenarios are checked in phase 2. Verify: "In the corridor", "Off to the side", "Partly in the corridor", "Head height", "Free side", "Background bleed", "Not on the floor", "Too close to see its feet", "Far away".
- [ ] 1.7 [Requirement: Watch window] Add the look timers, newest-frame-only processing, `pathFrame` and `pathEnd`. Verify: "Nothing there", "Hazard stays", "Stopped by the user", "Slow frames".
- [ ] 1.8 [Requirement: Look by Siri or Back Tap] Add `WhatsAheadIntent`. Verify: "Siri", "Existing phrase".

## 2. Phase 2: depth, unnamed hazards, vehicles
- [ ] 2.2 [Requirement: Hazards without a name] Add drops, overhangs and unnamed hazards to `PathGeometry`. Verify: "Steps down", "Branch", "Unnamed post", "Flat road".
- [ ] 2.3 [Requirement: Approaching vehicle] Add tracking and the growth-rate rule. Verify: "Car coming", "Walking towards a parked car", "Outside the corridor".
- [ ] 2.4 [Requirement: Speed, heat and battery] Add timing logs, the speed ladder, and the thermal and battery checks. Verify: "Budget", "Slow phone", "Hot", "Low battery".
