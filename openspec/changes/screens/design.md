# Design: screens

## Context
The core's View has screens 1, 1b, reading, 2, 3, 4, 5, 5b, 5c, 5d and 6. The design export has phone layouts at 390 points wide and colour tokens in `tokens.css`.

## Design decisions

### D1. SwiftUI, iOS 17 or later (Agreed)
`View(coreView) -> SwiftUI`
One screen per core screen id.

### D2. Colours and sizes from the design tokens (Agreed)
`tokens.css -> asset catalogue`
The two apps look alike.

### D3. Icon drawn from the web's mic (Proposed)
`scripts/icon.swift -> AppIcon.png`
The web app has no icon. The design's landing screen is one voice button, so the icon is that mic in white on `--accent`, with the soft ring.

## High-level architecture flow
```
core.onView(view) --> @Observable model --> SwiftUI screen for view.screen
```

## Low-level component design
- `ScreenModel`: holds the last View.
- One SwiftUI view per screen id, sharing the header, tiles and camera pane.

## Data contracts
`View` as in the core's `src/contract.js`.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
- The design is for the web. Camera and answer share one phone screen there; confirm this works with VoiceOver.

## Risks
- VoiceOver and the app's own voice competing is hard to get right without testing with users.
