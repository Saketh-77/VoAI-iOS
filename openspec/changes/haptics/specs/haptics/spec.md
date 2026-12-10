# Spec Delta

## Purpose
What the app says through vibration, and when it must stay still.

## ADDED Requirements

### Requirement: Vibration vocabulary
The app SHALL play each cue of the `VoAI-core` vocabulary with that cue's pattern, and SHALL define no pattern of its own.

#### Scenario: Each cue
- **WHEN** a cue is played
- **THEN** its pattern is the core's

#### Scenario: Counting taps
- **WHEN** one to ten pills are left
- **THEN** that many taps are felt

#### Scenario: No vibration motor
- **WHEN** the device cannot vibrate
- **THEN** the app works as before

### Requirement: Never over the microphone or the voice
The app SHALL not vibrate while it speaks, SHALL wait 120 ms after a vibration before opening the microphone or speaking and 150 ms after speaking before vibrating, and SHALL stop vibrating when the user speaks.

#### Scenario: Before listening
- **WHEN** a cue ends and the microphone opens
- **THEN** at least 120 ms pass between them

#### Scenario: After speech
- **WHEN** a reply ends
- **THEN** at least 150 ms pass before a cue

#### Scenario: User speaks
- **WHEN** the user starts speaking during a cue
- **THEN** the vibration stops at once

### Requirement: Guides the aim
While reading, the app SHALL vibrate for the aim signals it can detect, no more than 10 seconds in a row, and SHALL play no cue for a signal it cannot detect.

#### Scenario: Tilted
- **WHEN** the phone is tilted more than 15 degrees
- **THEN** the tilt cue repeats until it is flat

#### Scenario: Centred
- **WHEN** the strip is centred and the phone flat
- **THEN** the fast ticks play for one second and then the photo is taken

#### Scenario: Stuck
- **WHEN** 10 seconds pass without a good picture
- **THEN** the ticks stop and the app says what to do

#### Scenario: Not detected
- **WHEN** the app cannot detect a signal
- **THEN** its cue is never played

### Requirement: Marks danger and the count
For an expired medicine the app SHALL play the danger cue before the warning is spoken, and after a spoken pill count of one to ten it SHALL tap the count.

#### Scenario: Expired
- **WHEN** the answer is that the medicine has expired
- **THEN** three heavy thuds, 450 ms, then the warning

#### Scenario: Count
- **WHEN** a count of one to ten has been spoken
- **THEN** that many taps follow
