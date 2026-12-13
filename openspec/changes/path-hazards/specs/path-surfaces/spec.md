## ADDED Requirements

### Requirement: Walls, stairs, doors, boxes, pots and bags
On the path screen the app SHALL report a wall, stairs, a door, a box, a pot or a bag standing in the walking line within 10 metres, with its distance, using a segmentation model on the phone. Stairs SHALL be reported as on the ground. When the whole frame reads as stairs and the model places none, stairs SHALL be reported at the nearest floor in view.

#### Scenario: Wall ahead
- **WHEN** a wall stands 4 metres ahead
- **THEN** a wall is reported at about 4 metres with no free side

#### Scenario: Wall beside
- **WHEN** a wall runs beside the walking line, more than 0.5 metres away
- **THEN** it is not reported

#### Scenario: Stairs
- **WHEN** stairs start 3 metres ahead
- **THEN** stairs are reported at about 3 metres, on the ground

#### Scenario: Stairs from above
- **WHEN** the frame reads as stairs and the model places none
- **THEN** stairs are reported at the nearest floor in view

#### Scenario: Small things
- **WHEN** a cardboard box, a water pot or a bag is on the floor in the walking line
- **THEN** it is reported as a box, pot or bag

### Requirement: Potholes
The app SHALL report a pothole its pothole detector finds in the walking line, on the ground, only when most of the detection is open ground.

#### Scenario: Pothole ahead
- **WHEN** the detector finds a pothole 3 metres ahead
- **THEN** a pothole is reported at about 3 metres, on the ground

#### Scenario: Not on the ground
- **WHEN** the detector finds a pothole on a wall or on stairs
- **THEN** nothing is reported
