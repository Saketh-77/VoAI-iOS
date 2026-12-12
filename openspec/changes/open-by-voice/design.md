# Design: open by voice or shortcut

## Context
"Open VoAI" through Siri already works for any installed app. An iPhone 15 has no Action Button; Back Tap can run a shortcut.

## Design decisions

### D1. An App Shortcut (Agreed)
`AppShortcutsProvider { ReadMedicineIntent(openAppWhenRun) }`
It needs no setup for Siri, and appears in Shortcuts for Back Tap.

### D2. The same request as the on-screen button (Agreed)
`camera on; server status known or 3 s passed; engine.hear(strings.defaultQuestion)`
The core decides what happens, so nothing new is said or decided in the app.

## High-level architecture flow
```
Siri / Back Tap -> ReadMedicineIntent -> ReadRequest.pending -> AppModel (camera on) -> core
```

## Low-level component design
- `ReadMedicineIntent` in the app target: sets the request.
- `ReadRequest`: the request, kept until the app can serve it.
- `AppModel`: serves it once, after the camera starts.

## Data contracts
None.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
None.

## Risks
- Siri must know the app's name as spoken; this needs trying on the phone in the user's Siri language.
