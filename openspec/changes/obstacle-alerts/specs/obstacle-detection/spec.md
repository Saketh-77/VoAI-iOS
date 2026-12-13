## ADDED Requirements

### Requirement: Path screen on the phone
The app SHALL draw the core's path screen: the last path sentence in large text, the nearest hazard and the watch state, and a look button and a stop button that send the same events as "What's ahead?" and "Stop walking mode". Every element SHALL have a VoiceOver label. The landing screen SHALL also have a button that opens the path screen. Nothing else on any other screen SHALL change.

#### Scenario: Drawn from the View
- **WHEN** the core shows the path screen with a nearest hazard
- **THEN** the screen shows the last sentence, the hazard's name, distance and side, and the state, all read by VoiceOver

#### Scenario: Buttons
- **WHEN** the look or stop button is pressed
- **THEN** the core receives the same event as for the spoken phrase

#### Scenario: Opened from the landing screen
- **WHEN** the button on the landing screen is pressed
- **THEN** the path screen is shown with walking mode on, as for "Start walking mode"

#### Scenario: Screen stays on
- **WHEN** the path screen is shown
- **THEN** the phone does not lock by itself, and it may lock again as soon as another screen is shown

#### Scenario: Other screens unchanged
- **WHEN** any other screen is shown
- **THEN** it looks and behaves exactly as before this change, apart from the one button on the landing screen

### Requirement: Camera reads live on the path screen
While the path screen is shown the app SHALL read the rear camera continuously, about 5 frames a second, until the screen is left. The camera reading, torch and motion sensing for the path SHALL be off on every other screen and in the background.

#### Scenario: Live
- **WHEN** the path screen is shown and the user says nothing
- **THEN** what stands in the walking line is found and reported as the camera moves

#### Scenario: Asked
- **WHEN** the user asks "What's ahead?" and nothing is found
- **THEN** after 3 seconds the core is told the look is done, and the camera goes on reading

#### Scenario: Leaving the screen
- **WHEN** another screen is shown or the app goes to the background
- **THEN** the path reading and its torch stop at once

#### Scenario: Stale picture
- **WHEN** the camera has given no new frame for half a second, as during a call
- **THEN** nothing is reported from the old frame

#### Scenario: Medicine camera untouched
- **WHEN** a medicine is read after leaving the path screen
- **THEN** the reading camera, aiming and torch work exactly as before this change

### Requirement: Held upright
The app SHALL look only while the camera faces forward, within 35 degrees of level in portrait, and not covered. Otherwise it SHALL report the phone as held wrong, or as in a pocket when covered, and start looking as soon as it is held right.

#### Scenario: Upright
- **WHEN** the phone is held at chest height facing forward
- **THEN** frames are sent to the core

#### Scenario: Pointing down
- **WHEN** the camera faces more than 35 degrees down or up, or the phone is in landscape
- **THEN** no frames are sent and the core is told the phone is held wrong

#### Scenario: Covered
- **WHEN** the proximity sensor is covered or the frame is black
- **THEN** no frames are sent and the core is told the phone is in a pocket

#### Scenario: Corrected
- **WHEN** the phone is then held upright within the same look
- **THEN** frames are sent again without a new request

### Requirement: Torch in the dark
When the frame's mean brightness is under 45 of 255, the app SHALL turn the torch on and keep it on until the path screen is left. When it is still under 30 with the torch on, the core SHALL be told it is dark.

#### Scenario: Dark street
- **WHEN** the path screen is shown in a mean brightness of 30
- **THEN** the torch turns on and stays on while the path screen is shown

#### Scenario: No flicker
- **WHEN** the torch makes the frame brighter than 45
- **THEN** the torch stays on

#### Scenario: Still dark
- **WHEN** the brightness stays under 30 with the torch on
- **THEN** the frames tell the core it is dark

#### Scenario: Screen left
- **WHEN** the path screen is left
- **THEN** the torch is off, unless the user asked for it at start

### Requirement: Models on the phone
The app SHALL find objects in the walking path with a detector that runs on the phone with no network. It SHALL check the model against a pinned checksum, and SHALL not store, send or log any frame. When the model cannot load, it SHALL tell the core the models are missing. A depth model may be added later.

#### Scenario: Offline
- **WHEN** a look runs in flight mode
- **THEN** hazards are found and alerts are given

#### Scenario: No frame leaves
- **WHEN** a look runs with the phone's models
- **THEN** no frame is written to storage, sent over the network or put in a log; only counts and timings are logged

#### Scenario: Model missing
- **WHEN** a model file is missing or its checksum differs
- **THEN** no look runs and the core is told the models are missing

### Requirement: Hazards in the walking corridor
For each frame the app SHALL report every hazard whose body overlaps a corridor 1 metre wide, from the ground to 2.1 metres high and up to 10 metres ahead from one camera (20 with a depth model), with its distance, its height plane, its side and the side the user can step to. The distance SHALL come from where the hazard meets the ground; when a depth model runs, the median depth of the inner half of its box SHALL be used too, and the nearer of the two kept.

#### Scenario: In the corridor
- **WHEN** a chair stands 5 metres straight ahead
- **THEN** it is reported at 5 metres within 20%, at body height, in the centre

#### Scenario: Off to the side
- **WHEN** a parked scooter stands 2 metres to the left of the walking line
- **THEN** it is not reported

#### Scenario: Partly in the corridor
- **WHEN** a car's centre is outside the corridor but its side is inside it
- **THEN** it is reported

#### Scenario: Head height
- **WHEN** a depth model runs and a signboard's lower edge is 1.6 metres high, 3 metres ahead
- **THEN** it is reported at head height

#### Scenario: Free side
- **WHEN** a hazard covers the left of the corridor and the right is open for 0.6 metres
- **THEN** it is reported with the right side free; with neither side open, with no free side

#### Scenario: Background bleed
- **WHEN** a depth model runs and a thin pole stands in front of a far wall
- **THEN** its distance is the pole's, not the wall's

#### Scenario: Not on the floor
- **WHEN** an object's box ends above the horizon
- **THEN** it is not reported

#### Scenario: Too close to see its feet
- **WHEN** a large object's box is cut off by the bottom of the frame
- **THEN** it is reported no farther than the nearest floor the camera can see

#### Scenario: Far away
- **WHEN** an object meets the floor more than 10 metres away and no depth model runs
- **THEN** it is not reported

### Requirement: Hazards without a name
From depth alone, the app SHALL report a drop in the ground within 4 metres, something at head height with open space below it within 4 metres, and anything else standing in the corridor within 10 metres that the detector does not name.

#### Scenario: Steps down
- **WHEN** stairs go down 3 metres ahead
- **THEN** a drop is reported at about 3 metres

#### Scenario: Branch
- **WHEN** a branch hangs at 1.7 metres, 2.5 metres ahead, with open space below it
- **THEN** a head-height hazard is reported

#### Scenario: Unnamed post
- **WHEN** a post the detector has no class for stands 6 metres ahead
- **THEN** it is reported with no name

#### Scenario: Flat road
- **WHEN** the corridor is flat and empty
- **THEN** nothing is reported

### Requirement: Approaching vehicle
The app SHALL report a vehicle as approaching when its box grows at a rate of 40% or more per 300 milliseconds, over at least 3 frames within 600 milliseconds, while it overlaps the corridor.

#### Scenario: Car coming
- **WHEN** a car in the corridor grows by half in 300 ms
- **THEN** it is reported as approaching

#### Scenario: Walking towards a parked car
- **WHEN** the user walks towards a parked car at normal pace
- **THEN** it is not reported as approaching

#### Scenario: Outside the corridor
- **WHEN** a car grows fast outside the corridor
- **THEN** it is not reported as approaching

### Requirement: Watch window
The app SHALL process only the newest frame and send each processed frame's hazards to the core. A look the user asks for SHALL end 3 seconds after the last hazard, not earlier than 2 seconds after it started and at most 60 seconds after it started, and the app SHALL tell the core how it ended.

#### Scenario: Nothing there
- **WHEN** a look sees no hazard
- **THEN** it ends after 3 seconds and the core is told it is done

#### Scenario: Hazard stays
- **WHEN** a hazard stays in view
- **THEN** the look goes on, and ends after 60 seconds

#### Scenario: Stopped by the user
- **WHEN** the user says "Stop walking mode"
- **THEN** the path reading stops within 0.5 seconds

#### Scenario: Slow frames
- **WHEN** processing falls behind the camera
- **THEN** older frames are dropped, not queued

### Requirement: Speed, heat and battery
The app SHALL take no more than 120 ms from frame to hazard list, median, on the iPhone 15. When it is slower, it SHALL run depth on every other frame, then fall back to the detector alone with warnings up to 10 metres. It SHALL halve its frame rate when the phone is warm, stop when it is too hot, and stop walking wakes when the battery is at 15% or less, telling the core each time.

#### Scenario: Budget
- **WHEN** looks run for 5 minutes on the iPhone 15
- **THEN** the median from frame to hazard list is 120 ms or less, and the time is logged

#### Scenario: Slow phone
- **WHEN** the median goes over 200 ms with depth on every other frame
- **THEN** the detector runs alone and the core is told warnings go up to 10 metres

#### Scenario: Hot
- **WHEN** the phone reports a serious, then a critical thermal state
- **THEN** the frame rate halves, then looks stop and the core is told it is too hot

#### Scenario: Low battery
- **WHEN** the battery is at 15% or less
- **THEN** walking wakes stop, looks the user asks for still run, and the core is told once

### Requirement: Look by Siri or Back Tap
The app SHALL offer a Siri phrase, "What's ahead with VoAI", also usable from a shortcut such as Back Tap, that opens the path screen and starts a look. The existing Siri phrase SHALL work as before.

#### Scenario: Siri
- **WHEN** the user says "What's ahead with VoAI"
- **THEN** the app opens on the path screen and a look starts

#### Scenario: Existing phrase
- **WHEN** the user says "Read my medicine with VoAI"
- **THEN** it does exactly what it did before this change
