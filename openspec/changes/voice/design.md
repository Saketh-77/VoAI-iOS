# Design: voice

## Context
The contract's speech stream takes 16 kHz, 16-bit mono PCM in frames of about 100 ms. Speech to text is billed by time (`voice-for-eyes` issue #57).

## Design decisions

### D1. AVAudioEngine with voice processing (Proposed)
`inputNode.setVoiceProcessingEnabled(true)`
It cancels the app's own voice, so the microphone can stay open while it speaks.

### D2. Quiet period of two minutes (Proposed)
`if now - lastSpeech > 120s and not speaking and not reading: stop`
Long enough to fetch a strip; short enough not to pay for an idle phone.

### D3. AVSpeechSynthesizer as fallback (Proposed)
`tts(server) ?? tts(device)`
It works offline.

## High-level architecture flow
```
mic --> 16 kHz PCM --> /ws/stt --> transcript --> core.hear()
core.say(text) --> /api/tts (else device voice) --> speaker
```

## Low-level component design
- `Listener`: audio engine, resampling, `SpeechStream`, idle timer.
- `Speaker`: server audio or device voice, returns `end`, `cancelled` or `unspoken`.

## Data contracts
`hear({ text, sttLang, probability })`, as in the core's host contract.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
- The right quiet period, from trying it with users.

## Risks
- Echo cancellation on speaker output may not be enough on every phone.
