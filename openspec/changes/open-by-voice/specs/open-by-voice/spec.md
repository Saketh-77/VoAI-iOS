# Spec Delta

## Purpose
Starting the app and a reading without touching the screen.

## ADDED Requirements

### Requirement: Read by voice or shortcut
The app SHALL offer a shortcut that opens it and reads the medicine shown, run by Siri or by any control that can run a shortcut.

#### Scenario: Siri, app closed
- **WHEN** the person says "Read my medicine with VoAI"
- **THEN** the app opens and starts a reading

#### Scenario: App already open
- **WHEN** the shortcut is run while the app is on screen
- **THEN** a reading starts

#### Scenario: Back Tap
- **WHEN** Back Tap is set to the shortcut and the back of the phone is tapped
- **THEN** the app opens and starts a reading

#### Scenario: No network
- **WHEN** the shortcut is run with no network
- **THEN** the reading is made on the phone
