# Design: server-client

## Context
Contract: `docs/api/contract.md` in `voice-for-eyes`. The cloud server answers `401` without the token. A token inside an app can be extracted, and rate limits are shared by all users.

## Design decisions

### D1. Host name committed, token not (Agreed)
`Server.xcconfig: VOAI_SERVER_HOST ; Secrets.xcconfig (ignored): VOAI_APP_TOKEN`
The host name is already in public certificate logs; the token is what protects the server.

### D2. No address field in the app (Agreed)
`host = Info.plist[VOAI_SERVER_HOST]`
A blind user should not have to type an address.

### D3. URLSession only (Agreed)
`URLSession, URLSessionWebSocketTask`
Both send the header; no library is needed.

### D4. No token in a release build (Agreed)
`Release target settings: VOAI_APP_TOKEN = ""`
Only a development build on the owner's phone is signed in. Anything built to be shipped is not.

## High-level architecture flow
```
Server.xcconfig + Secrets.xcconfig --> Info.plist --> ServerClient --HTTPS/WSS, Bearer--> Caddy --> backend
```

## Low-level component design
- `ServerConfig`: reads the two values, adds `https://` or `wss://`.
- `ServerClient`: one method per route; every method returns a value or `unavailable`.
- `SpeechStream`: sends 16 kHz PCM frames, receives transcripts.

## Data contracts
Request and response models exactly as in contract version 1. Decoding ignores unknown keys.

## Tool schemas
None.

## Agent flow
None.

## Open decisions
- How a shipped app signs in. A release build has no token, so it says it is not set up. Decide before the app is given to anyone.
- A domain in place of `sslip.io`. Decide before the app is given to anyone, because the address is built in.

## Risks
- Anyone who takes the app apart gets the token and can spend on the server's keys. Enough for testing, not for a public release.
