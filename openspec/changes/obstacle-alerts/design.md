# Design: obstacle-alerts

## Context
Source: `source-2026-12-13.md`, the owner's text of 13 December 2026, written for Android (CameraX, TFLite). It ends mid-sentence at "Budget Device Fallback". What is said and played, the tiers and the path screen's content are decided in VoAI-core, change `obstacle-alerts`; this change measures and draws.

**Live on the phone** (owner, 13 December 2026, D19): phase 1 finds objects with a detector on the phone, one camera, up to 10 metres. It replaces the Cloud Vision photo checks of D15, D17 and D18. Phase 2 adds a depth model (D2, D4, D8), tracking of approaching vehicles (D9) and the speed ladder (D13).

The owner's rules for this change: add-only, and **existing flows are never impacted**; a path screen of its own, separate from the medicine view; the screen is used by voice. Cut the tag `pre-obstacle-alerts-<date>` on main before any code.

What exists: `Camera.swift` (reading camera, torch before the photo), `AimGuide.swift` (motion sensor while aiming), `Haptics.swift` (`CueScheduler`: the motor never runs with the speaker, haptics D4), `Listener.swift` (listens whenever on screen), `Screens.swift`, the Siri phrase from `open-by-voice`. None of them change behaviour. The path code is new files, and it is wired in only where the path screen is drawn.

## Design decisions

### D1. Its own camera session, only on the path screen (Proposed)
`PathCamera: AVCaptureSession(rear wide, 640x480, <=15 fps, alwaysDiscardsLateVideoFrames) ; runs iff view.screen == 'path' && looking`
Plain English: the reading camera is left exactly as it is. The path screen has its own session that exists only while that screen is shown, so the two never run together and the reading flow cannot be affected.

### D2. Models: Depth Anything V2 Small and a COCO detector, through Core ML (Proposed, see O1)
`depth = DepthAnythingV2SmallF16.mlpackage (Apple's Core ML release, Apache-2.0) ; detector = YOLOv8n Core ML export (source's choice) ; both on the Neural Engine, run together`
Plain English: Apple publishes Depth Anything V2 Small already converted for iPhones. The detector is the one the source names, run through Core ML instead of TFLite, which is the iPhone's native way. Its licence is an open decision (O1).

### D3. Models fetched at build, checked, not committed (Proposed)
`scripts/fetch-models.sh: curl pinned URL -> shasum -a 256 == pinned ; else build fails`
Plain English: about 55 MB of model files would bloat the repository. They are downloaded when building and checked like the core release, so a changed file cannot slip in. At run time nothing is downloaded.

### D4. Metric distance from the ground the phone can see (Proposed)
```
pitch, roll   <- CMDeviceMotion.gravity            (filtered, not raw accelerometer)
fy, cy        <- camera intrinsics (AVCaptureDevice / cameraCalibrationData)
h = 1.3 m     (phone held at chest height)
ground row y below horizon: Z_ground(y) = h / tan(pitch_down + atan((y - cy) / fy))
depth model gives relative inverse depth d(x, y)
fit 1/Z = a*d + b on corridor rows 0.80..1.0 that look like flat ground (median of per-row fits, residual < 15%)
no good fit -> last fit if under 2 s old, else ground-contact only (D6)
```
Plain English: Depth Anything gives "nearer or farther", not metres. The ground just in front of the user is at a distance the phone can work out from how it is tilted and how high it is held. That patch of ground is the ruler that turns the depth map into metres, frame by frame. If someone stands right in front and hides the ground, the last ruler is reused for up to 2 seconds.

### D5. The corridor is a box in the world, not a fixed shape on the image (Proposed)
`corridor = { |X| <= 0.5 m, 0 <= height <= 2.1 m, 0.5 m <= Z <= 20 m } ; projected each frame with pitch and intrinsics`
`in corridor iff box's [X_left, X_right] at its distance overlaps [-0.5, 0.5] and its height span overlaps [0, 2.1]`
Plain English: the source's trapezoid (`y` from 0.35) cuts off everything above about 1.6 metres when the phone is held level, which is exactly where signboards hit heads. A wide car whose centre is outside the line but whose side is in it would also be dropped by a centre test. A real 1 × 2.1 × 20 metre box, redrawn as the phone tilts, catches both. The source's trapezoid is the fallback when the intrinsics are unknown.

### D6. Distance: inner half median, cross-checked with where it meets the ground (Proposed)
`D_depth = median(Z over inner 50% of box) ; D_ground = Z_ground(box.bottom) if bottom below horizon and box not cut by frame edge ; D = min(D_depth, D_ground) when they differ > 40%, else D_depth`
Plain English: the inner half avoids picking up the wall behind a pole, as the source asks. Where the object stands on the ground, its foot gives a second, geometric distance. When the two disagree, the nearer one is used, because warning early is the safer mistake.

### D7. Height plane from real height, not only the box centre (Proposed)
`plane = head if bottom edge height >= 1.0 m and top >= 1.4 m ; ground if kind == drop ; else body` (source's `centerY` thresholds used only with the trapezoid fallback)
Plain English: the box centre on the screen moves as the phone tilts. Height above the ground, worked out from the distance, does not. Something whose lower edge is above a metre is what a cane passes under.

### D8. Hazards with no name come from the depth map (Proposed)
```
drop:     ground rows within 4 m where measured Z exceeds Z_ground by > 35% over >= 8% of the corridor width, contiguous
overhang: corridor cells 1.0..2.1 m high, Z <= 4 m, with the cells below them farther than 4 m
unnamed:  corridor cells 0..2.1 m high, Z <= 10 m, rising > 0.3 m above the ground, covering >= 10% of corridor width, no detector box over them
```
Plain English: a general detector has no class for stairs, drains, poles or branches. The depth map shows them anyway: the ground suddenly falls away, something hangs with space under it, or something stands up from the ground. Small curbs and potholes are not promised (Risks).

### D9. Tracking and the approaching vehicle (Proposed)
`track: match boxes of the same class across frames by IoU >= 0.3 ; growth = h_t / h_{t-k}, k >= 2 frames, span <= 600 ms ; approaching iff vehicle && growth rate >= 1.4 per 300 ms && overlaps corridor`
Plain English: walking towards a parked car makes it grow by about 10% in 300 ms; a car driving at the user makes it grow much faster. The rate is per time, not per frame, so a slow phone still works.

### D10. Upright, pocket and torch (Proposed)
`upright iff portrait && |pitch| <= 35° ; pocket iff proximityState || mean Y < 5 ; torch on iff mean Y < 45, off only when the look ends ; dark iff mean Y < 30 with torch`
Plain English: the source said "within 35°" and "more than 75° down" and left the angles in between undecided; everything outside 35° counts as held wrong. Turning the torch off as soon as the frame is bright would flicker, because the torch is what made it bright, so it stays on until the look ends. Proximity sensing is switched on only on the path screen, because it darkens the screen when covered.

### D11. Walking wake from the motion sensor (Dropped, see D19)
`steps: userAcceleration along gravity > 0.12 g peaks, >= 250 ms apart, 50 Hz ; walking iff >= 4 steps in 4 s ; stop iff walking then no step for 1.2 s ; at most 1 wake / 10 s`
Plain English: Apple's pedometer reports steps late, so the raw motion sensor is used, with no extra permission. It runs only on the path screen.

### D12. Window and frame flow (Proposed)
`look: start -> frames -> end at max(start + 2 s, lastHazard + 3 s) or start + 60 s ; one frame in flight ; pathFrame per processed frame on the core queue`
Plain English: the source says 3 seconds clear in one place and 5 to 15 seconds in another. Here a look ends 3 seconds after the last hazard and never before 2 seconds, so a single question is answered quickly. A busy street keeps the camera on for at most a minute before it rests.

### D13. Speed ladder (Proposed, the source's fallback text is missing, see core O3)
`median(frame -> hazards) over last 30 frames: > 120 ms -> depth every other frame (reuse last depth map, shifted by tracks) ; > 200 ms -> detector only, D_ground only, limits.maxMetres = 10 ; models fail -> pathEnd no_model`
`thermalState .serious -> 7 fps ; .critical -> pathEnd hot ; battery <= 15% && !charging -> no walking wakes, pathEnd battery once`

### D14. Siri phrase hands the core the spoken phrase (Proposed)
`AppIntent "What's ahead with VoAI" -> open app -> assistant.hear({ text: "What's ahead?", sttLang: current })`
Plain English: the new phrase does exactly what saying "What's ahead?" in the app does, so the core decides, and the existing Siri phrase is untouched.

### D15. Phase 1 check: one sharp photo, its tilt, the server (Dropped, see D19)
```
look or walking stop -> collect frames for 0.4 s -> pick the sharpest (existing sharpness measure, read only)
-> save gravity with it -> JPEG, 640 px long side, quality 0.7 (~50 KB) -> POST /api/path (3.5 s limit)
reply age > 2.5 s -> discard ; objects -> D16 -> pathFrame({ source: 'cloud', ... })
next photo >= 1.5 s after the last was sent, one in flight, while the look lasts (D12)
```
Plain English: a blurred photo from a walking user finds fewer objects, so the sharpest of a short burst is sent. The tilt is saved with that photo, because the user may tilt the phone before the answer comes. An answer older than 2.5 seconds is about where the user was, not where they are.

### D16. Distance from where the object meets the floor (Proposed)
```
v = box.y + box.h (bottom edge, fraction of image height) ; y_px = v * H
angle below horizon = pitch_down + atan((y_px - cy) / fy)
Z = h / tan(angle)                  only if angle > 2° and box bottom < 0.98 (not cut by the photo edge)
X = (centre_x_px - cx) * Z / fx      ; span = [X_left, X_right] the same way
keep iff Z <= 10 m and span overlaps [-0.5, 0.5] (D5)
```
Plain English: a chair's legs touch the floor at the bottom of its box. How far below the horizon that point is, given the phone's tilt and a holding height of 1.3 m, gives the distance. This is good to about 15% from 1 to 6 metres and rough up to 10. A box cut off by the bottom of the photo has no visible foot, and a box ending above the horizon (a signboard) does not stand on the floor, so both are skipped; head-height warnings come with phase 2.

### D17. Cloud Vision boxes into hazards (Dropped, see D19)
`drop names in {Furniture, Vehicle, Land vehicle, Wheel, Tire, Clothing, Footwear, Human face, ...generic} when a specific box overlaps them by IoU >= 0.6 ; plane = body ; free side from D5 ; approaching = false`
`track: same name and |ΔX| < 0.5 m and Z not grown by > 2 m since the last check -> same track, else new`
Plain English: Cloud Vision often adds a broad "Furniture" box over a "Chair". Keeping both would double the alerts and make a path look crowded. Photos 1.5 seconds apart cannot be matched by overlap, so a hazard counts as the same when it has the same name and is about where it would be after a few steps.

### D18. Cloud help and the network decide before any photo is sent (Dropped, see D19)
`look: !cloudState().enabled -> pathEnd cloud_off ; !online -> pathEnd offline ; server error e -> pathEnd e (off|key_not_set -> key_not_set)`
Plain English: photos of the street leave the phone in phase 1, so they are sent only when the user has switched cloud help on, as for room descriptions. Without it, the user is told why nothing happens.

### D19. Live detection on the phone replaces the photo checks (Agreed, 13 December 2026)
```
path screen shown -> frame (about 5 a second) -> YOLOv3 Int8 (Core ML, 62 MB, on the phone) -> D16 -> pathFrame({ source: 'device' })
```
Plain English: the owner asked for a live reading, not photo uploads. D15, D17 and D18 (Cloud Vision) are dropped, and so is the walking wake (D11): the camera simply reads while the path screen is shown. YOLOv3 is used in place of YOLOv8n because it is public domain (darknet licence), so it can ship with these Apache-2.0 repositories, and Apple publishes it as a Core ML model. On test photos the full model found chairs that the small one missed. A large box cut off by the bottom of the frame now counts as very close, because skipping it would drop the nearest hazards. The server's `POST /api/path` is left in place, unused by this app.

## High-level architecture flow
```
voice ──> core ──> View 'path' ──> PathScreen (SwiftUI)
                └─> ports.watchPath(walk_on | look | walk_off) ──> PathWatcher
phase 1: Camera ──> PathDetector ──> PathGeometry (D16) ──> pathFrame
phase 2:
PathWatcher: Walking (motion) ─┐
             Pose (gravity, proximity) ─> PathCamera ──> PathModels (detector ‖ depth, ANE)
                                               └──> PathGeometry (D4-D9) ──> assistant.pathFrame
core ──> ports.haptic(path_*) / say ──> CueScheduler / Speaker   (unchanged)
```

## Low-level component design
New files only, in `Sources/VoAIPhone/Path/`:
- `PathWatcher`: state machine `off -> resting -> looking -> resting`; owns the window timers, the speed ladder and the thermal and battery checks; calls `pathFrame` and `pathEnd`.
- `PathCamera`: the session from D1, torch rule from D10, mean-Y on the Y plane.
- `PathModels`: loads and checks both models, runs them concurrently, returns boxes and a depth map.
- `PathGeometry`: pure Swift, no Apple frameworks beyond simd; calibration, corridor, distance, plane, drops, overhangs, free side, tracks. Unit-tested with synthetic depth maps and boxes.
- `PathDetector`: phase 1, D19; loads the pinned model and returns objects with boxes.
- `Walking`, `Pose`: motion sensing for D10 and D11.
- `PathScreen`: draws `view.path`; large text, VoiceOver labels; sets `isIdleTimerDisabled` while shown.
- `WhatsAheadIntent`: the App Intent from D14.
- Wiring: `AppModel` adds `watchPath` to the ports and shows `PathScreen` for `screen == 'path'`. No existing function changes.

## Data contracts
`pathFrame`, `pathEnd`, `watchPath` and `view.path` are defined in VoAI-core `docs/host-ports.md` (change `obstacle-alerts`). Internal:
```swift
struct Hazard { let track: Int; let label: String?; let kind: Kind /* object, drop, overhang */
                let metres: Double; let plane: Plane; let side: Side; let free: Side?; let approaching: Bool }
```
Log line per look (no image): `{ why, frames, medianMs, p95Ms, ladderStep, hazards, endReason }`.

## Tool schemas
None.

## Agent flow
None. Requests are understood by the core.

## Open decisions
- **O1. Detector licence.** YOLOv8n (Ultralytics) is AGPL-3.0; this repository is Apache-2.0. Shipping it likely puts the app under the AGPL. Options: accept AGPL; use an Apache-2.0 detector such as EfficientDet-Lite0 (slower and less accurate on small, far objects); or use YOLOv8n only for the hackathon build. Needs the owner's decision.
- **O2. Phone height.** 1.3 m is assumed. A taller or shorter user moves all distances by the same proportion; a setting could be added later.
- **O3.** The core's O1 to O4 apply here too.

## Risks
- **Phase 1 is short-sighted.** One camera, nothing past 10 m; no drops, head-height hazards or approaching vehicles. Reading live uses battery and warms the phone.
- **Far tiers are rough.** At 20 m the ground is about 4° below the horizon; a 1° tilt error moves it to 16 or 28 m. The core rounds far distances (its D7). A chair at 20 m is about 10 pixels tall, so far warnings are mostly people and vehicles.
- **Drops and curbs.** Monocular depth finds stairs and open drains a few metres ahead; a 15 cm curb or a pothole is not promised. The cane stays the main tool, and the app says so.
- **Heading.** The corridor follows where the phone points, not where the user walks.
- **Thermal.** Camera, two models and the torch together will warm the phone; long looks are capped at 60 s.
- **Testing.** The distances need a measured walk with real obstacles at 2, 3, 5, 10, 15 and 20 m, in day and night light, before any task is ticked.
