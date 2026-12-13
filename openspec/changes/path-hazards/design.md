# Design: path-hazards

## Context
YOLOv3 knows 80 kinds of object and none of them is a wall, stairs, a box or a pothole. Owner, 13 December 2026.

## Design decisions

### D1. Apple's DETR segmentation for surfaces (Agreed)
`DETRResnet50SemanticSegmentationF16P8, pinned revision and checksums ; frame scaleFill -> 448x448 class mask`
Plain English: it colours every part of the picture by what it is, including walls, stairs, doors and cardboard. It is Apache-2.0 and published by Apple for the phone. The object detector stays as it was, for objects.

### D2. Distance from the lowest cell in each column (Agreed)
```
column -> lowest run of 4 cells of the kind -> metres = 1.3 / tan(angle below horizon) ; at the bottom edge -> nearest floor
keep columns within 0.5 m of the walking line ; together at least 0.4 m wide (wall, door), 0.3 (stairs), 0.15 (box, pot, bag)
distance = the near quarter of them
```
Plain English: where a wall or a first step meets the floor tells how far it is. A wall beside the path is left out, as beside-the-path objects are.

### D3. Stairs the mask misses (Agreed)
`classifier "stairs" >= 0.7 and mask stairs < 0.5% of the frame -> stairs at the nearest floor in view`
Plain English: seen from the top, stairs are often not coloured as stairs, but the whole picture still reads as stairs. Where they start is unknown, so the warning is given as close.

### D4. A small pothole detector, trained for this app (Agreed)
`Create ML object detector <- "road damage" v3, Roboflow Universe, CC BY 4.0, 582 training photos ; committed to the repo`
Plain English: no ready model knows potholes. This one is trained on a few hundred road photos, so it will miss some
(66% mean average precision at 50% overlap on the set's 80 held-back photos).

### D5. A pothole only on open ground (Agreed)
`keep a pothole box iff >= 70% of its mask cells are road, pavement, earth, gravel, sand or water`
Plain English: the training photos were all potholes, so the detector alone also reports them on walls, stairs and bags. The
mask knows where the road is.

## High-level architecture flow
```
Camera frame -> PathDetector (YOLOv3, DETR, pothole, classifier) -> PathGeometry -> pathFrame -> VoAI-core
```

## Low-level component design
- `PathDetector`: loads and checks the models, runs them on one frame.
- `PathGeometry.surfaces`: mask to spans (D2, D3), merged with object hazards; stairs and potholes are `plane: 'ground'`.

## Data contracts
`PathScene { width, height, classes }`, `PathSpan { name, metres, left, right }`; `pathFrame` unchanged.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
None.

## Risks
- Potholes and stairs going down are the weakest and are not promised. The cane stays the main tool.
- A plain wall filling the frame can be taken for a floor and missed.
- More models warm the phone and use battery; the existing heat check stops the path reading.
