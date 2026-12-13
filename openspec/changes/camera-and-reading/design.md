# Design: camera-and-reading

## Context
The web app reads through `/api/ocr` with PaddleOCR in the browser as its fallback, and counts through `/api/vision/fallback`. The core supplies `readCloud`, `readOriented`, `readWith` and `countFrames` for combining frames.

## Design decisions

### D1. AVFoundation for capture (Agreed)
`AVCaptureSession(back) -> frames`
It gives frames and torch control.

### D2. Apple Vision reads on the device (Agreed)
`VNRecognizeTextRequest -> [TextLine]`
It is built in, so no model is shipped.

### D3. Sharpness is measured on the device (Agreed)
`pick max(laplacianVariance(frames))`
A blurred frame is never sent.

### D4. Measure with Accelerate (Proposed)
`vDSP_f3x3, vDSP.meanSquare`
Plain loops over every pixel took seconds in a development build, which is what runs on the phone.

### D5. The torch before the photo (Agreed)
`mean(frame) < 60 -> torch on, settle 400 ms, aim, photos ; 5 s idle -> torch off`
Torch after a dark photo wasted that photo. A torch on every photo would glare off foil strips.

## High-level architecture flow
```
core: capture() --> camera frames --> sharpest two --> /api/ocr  (else Apple Vision) --> core combine --> {reading, quality}
```

## Low-level component design
- `Camera`: session, torch, frames.
- `Readers`: `ServerReader`, `DeviceReader`, both returning the core's text-line shape in camera-frame pixels.
- `Counting`: frames to `/api/vision/fallback`, replies to `countFrames`.

## Data contracts
JPEG, base64, at most 4,000,000 characters each. Text line: `{ text, score, box: { x, y, w, h }, size }`.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
- Apple Vision reads few Indian scripts. Labels are mostly printed in English; check on real strips.

## Risks
- The on-device reader may do worse than the server on foil and embossed expiry dates.
