# Spec Delta

## Purpose
How the app listens and speaks, and when it stops listening.

## ADDED Requirements

### Requirement: Listens and passes on what was said
The app SHALL stream microphone audio to the server while listening and give the core each finished sentence with its language.

#### Scenario: A question
- **WHEN** the user asks something
- **THEN** the core receives the words and the language

#### Scenario: Voice input unavailable
- **WHEN** the server cannot take speech
- **THEN** the app says so and the controls still work

#### Scenario: No permission
- **WHEN** microphone access is refused
- **THEN** the app says so and how to allow it

### Requirement: Speaks exactly what the core says
The app SHALL speak the core's words unchanged, with the server's voice and, when that fails, the device's.

#### Scenario: Server voice
- **WHEN** the server can speak
- **THEN** the reply is played from it

#### Scenario: No server voice
- **WHEN** the server voice fails or is too slow
- **THEN** the device speaks the same words

### Requirement: Stops when the user speaks
The app SHALL stop speaking when the user starts to speak, and SHALL not take its own voice for a question.

#### Scenario: Barge-in
- **WHEN** the user speaks during a reply
- **THEN** the app stops speaking at once and listens

#### Scenario: Own voice
- **WHEN** the microphone picks up the reply
- **THEN** it is not answered as a question

### Requirement: Does not listen when unused
The app SHALL stop listening when it leaves the screen or after a quiet period, say that it has stopped and start again from one easy action.

#### Scenario: Left the screen
- **WHEN** the app is in the background or the phone is locked
- **THEN** the microphone and the stream are closed

#### Scenario: Quiet
- **WHEN** nothing is said for the quiet period
- **THEN** the app says it has stopped listening and closes the stream

#### Scenario: Start again
- **WHEN** the user taps anywhere on the screen
- **THEN** it listens again
