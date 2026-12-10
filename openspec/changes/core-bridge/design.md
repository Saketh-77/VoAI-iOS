# Design: core-bridge

## Context
The app pins `VoAI-core` v1.1.0, which adds the vibration cues. It publishes `voai-core.js`, one script that defines `VoAICore`, and `SHA256SUMS`. It needs ES2022 and `Intl`, and has no DOM, network or timers. The bundled core ran in macOS JavaScriptCore on 2026-12-10; it has not been run on an iPhone.

## Design decisions

### D1. JavaScriptCore runs the released script (Agreed)
`JSContext <- voai-core.js(release v)`
iOS ships the engine, so the rules are the same bytes everywhere.

### D2. The release file is committed with its checksum (Agreed)
`Sources/VoAIKit/Vendor/voai-core.js + SHA256SUMS ; build: shasum -c`
A build needs no network and cannot silently take another version.

### D3. One serial queue owns the context (Agreed)
`queue.async { assistant.hear(u) }`
A JavaScript context is single-threaded.

### D4. Host functions return promises (Agreed)
`swift async -> JS Promise(resolve)`
The core already waits with `await`.

### D5. A new core for each session (Proposed)
`background -> engine.end(); engine = CoreEngine(ports)`
The web app starts afresh on a reload. A new core is the same, with nothing to clear by hand.

## High-level architecture flow
```
Swift: camera, speech, network, screen  <-- host functions -->  JSContext: voai-core.js
utterance --> assistant.hear(...)
core --> onView(view) --> SwiftUI
```

## Low-level component design
- `CoreEngine`: loads the script, creates the assistant, owns the queue.
- `HostPorts`: one Swift closure per function of `docs/host-ports.md` in `VoAI-core`.
- `console.error` is mapped to the app's log.

## Data contracts
The View, Reading and text-line shapes of the core's `src/contract.js` and `docs/host-ports.md`. They are decoded from the JavaScript values.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
- Whether to take the version the server offers instead of the committed one. That waits for the `core-version` change in `voice-for-eyes` and for Apple's rules on downloaded code.

## Risks
- JavaScriptCore on a real iPhone is unverified. It is the first thing to try; if it fails, the approach changes.
