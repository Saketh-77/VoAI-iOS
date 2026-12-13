# Design: voice

## Context
The contract's speech stream takes 16 kHz, 16-bit mono PCM in frames of about 100 ms. Speech to text is billed by time (`voice-for-eyes` issue #57).

## Design decisions

### D1. AVAudioEngine with voice processing (Agreed)
`inputNode.setVoiceProcessingEnabled(true)`
It cancels the app's own voice, so the microphone can stay open while it speaks.

### D2. Listening lasts as long as the screen (Agreed)
`on screen -> listening ; now - lastUse >= 120s -> allow lock -> background -> microphone closed`
The owner asked on 2026-12-13 for questions always to be taken. The 2-minute mute and the "Always listening" setting are gone. A phone set never to lock goes on streaming, which is billed by time (`voice-for-eyes` issue #57).

### D3. AVSpeechSynthesizer as fallback (Agreed)
`tts(server) ?? tts(device)`
It works offline.

### D4. The web app's reconnect rules (Agreed)
`closed -> sleep(min(2^n, 15)) -> open(language); blocked on key_not_set | invalid_subscription_key`
Taken from `web/js/io/stt.js`. A first drop is silent because the server drops a quiet stream every minute.

### D5. The loudspeaker's video-call mode (Proposed)
`AVAudioSession(.playAndRecord, mode: .videoChat) ; configuration change or interruption end -> restart engine`
Replies sounded quiet and robotic in the phone-call mode. Echo cancellation stays. To be judged by ear.

## High-level architecture flow
```
mic --> 16 kHz PCM --> /ws/stt --> transcript --> core.hear()
core.say(text) --> /api/tts (else device voice) --> speaker
```

## Low-level component design
- `Listener`: audio engine and resampling.
- `SpeechLink`: keeps one `SpeechStream` open.
- `Speaker`: server audio or device voice, returns `end`, `cancelled` or `unspoken`.

## Data contracts
`hear({ text, sttLang, probability })`, as in the core's host contract.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
- The right time before a quiet phone may lock, from trying it with users.

## Risks
- Echo cancellation on speaker output may not be enough on every phone.
