# Design: privacy-and-calls

## Context
The web app opens a `tel:` link. iOS asks the user to confirm a call started by an app.

## Design decisions

### D1. UserDefaults for settings, nothing else (Proposed)
`persist(settings) only`
There is nothing else to keep.

### D2. The `tel:` URL (Proposed)
`open(tel:108) -> system prompt`
An app cannot call without the user confirming.

## High-level architecture flow
```
core: dial(number) --> canOpenURL(tel:) --> system call prompt --> true | false
```

## Low-level component design
- `SettingsStore`, `Permissions`, `Dialler`.

## Data contracts
Settings: speech speed, cloud help, always listening, torch at start, language.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
None.

## Risks
- The server logs the words and label text it is sent. That is the server's behaviour and is stated in its contract.
