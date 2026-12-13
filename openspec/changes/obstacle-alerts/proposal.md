# Proposal: obstacle-alerts

## Why
A white cane misses things at head height and gives no warning of what is further ahead. The owner asked on 13 December 2026 for camera-based warnings from 20 metres down to under 3 metres, worked out on the phone with no network (`source-2026-12-13.md` in this change).

## What changes
Everything is added. **Existing flows are never affected**: the medicine screens, their camera, aiming, reading, voice, haptics and Siri phrase behave exactly as today.
- Draws the core's new path screen, reached and used by voice, with buttons as a fallback.
- On that screen only: the rear camera reads live until the screen is left.
- **Phase 1, live on the phone** (owner, 13 December 2026): a detector on the phone finds objects in each frame and places them from where they meet the floor and the phone's tilt, up to 10 metres. No frame leaves the phone.
- **Phase 2:** a depth model and tracking find hazards and measure their distance in a 1-metre-wide walking corridor up to 20 metres ahead, including drops and things at head height. Each frame's hazards go to the core, which decides what is played and said.
- Checks that the phone is held upright, lights the torch in the dark, slows down or stops when the phone is slow, hot or low on battery, and says why through the core.
- A second Siri phrase, "What's ahead with VoAI", also usable from Back Tap, opens the path screen and looks.

Not included: waking near a destination or a road crossing (no route exists; see the core's O2), volume-button shortcuts (iOS does not allow them), and LiDAR (the iPhone 15 has none).

## Capabilities
### New capabilities
- `obstacle-detection`: Finding and measuring hazards on the walking path with the camera, on the path screen only.
### Modified capabilities
None.

## Impact
New app code. Phase 1 needs voice-for-eyes `path-objects` on the server. Phase 2 adds two bundled models (about 55 MB, fetched at build time and checked against pinned checksums, not committed). Needs VoAI-core with `obstacle-alerts` (path screen, `watchPath`, `pathFrame`, `pathEnd`, path cues).
