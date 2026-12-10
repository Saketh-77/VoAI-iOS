# Tasks

## 1. Build
- [ ] 1.1 [Requirement: Runs the released core] Add the pinned release with its checksum check and start it in JavaScriptCore. Verify: "Same answer as the web app", "Version is explicit", "Damaged file".
- [ ] 1.2 [Requirement: Every host function is supplied] Write the bridge between the core's host functions and Swift, with a stand-in host for tests. Verify: "Complete host", "Cannot count", "A function fails".
- [ ] 1.3 [Requirement: The app stays responsive] Run the core on one queue of its own and connect its promises to Swift. Verify: "Slow server", "Interrupted".
