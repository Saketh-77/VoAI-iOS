# VoAI-iOS

The iPhone app of [Voice for Eyes](https://github.com/sowmya-dev/voice-for-eyes), a voice assistant that reads medicine strips for blind and low-vision people.

**Status:** first version, run on an iPhone 15 in a development build; **many scenarios are still unchecked there**. What each spec still needs is noted in its `tasks.md` under [openspec/changes/](openspec/changes/).

| Folder | What it holds |
|---|---|
| [`Sources/VoAIKit`](Sources/VoAIKit) | Running the shared core, calling the server, reading a label. Tested on a Mac |
| [`Sources/VoAIPhone`](Sources/VoAIPhone) | Camera, microphone, speaker, vibration and screens |
| [`App`](App) | The Xcode project that puts them on a phone |

## Run it on your iPhone

Once:

1. Install **Xcode** from the Mac App Store, open it, and let it download the **iOS** platform.
2. Xcode → Settings → Accounts: add your Apple ID. A free account works; the app then stops after 7 days until you run it again.
3. Connect the iPhone by cable and tap **Trust**. On the phone, turn on Settings → Privacy & Security → **Developer Mode**.
4. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` and put in the server's token. Without it the app reads labels but cannot hear you. The token goes only into a development build; see the table below.

Then:

1. Open `App/VoAI.xcodeproj`. When asked about the `VerifyCore` plugin, choose **Trust & Enable**.
2. Select the **VoAI** target → Signing & Capabilities → choose your team. If Xcode says the bundle identifier is taken, change it to one of your own.
3. Pick your iPhone at the top of the window and press **Run** (⌘R).
4. The first time, the phone may ask you to trust the developer: Settings → General → VPN & Device Management.

## Test

    ./scripts/test.sh

Works with Xcode or with just the command line tools. The core is the released file in `Sources/VoAIKit/Vendor`; the build fails if it does not match its checksum. To take a newer release, replace that file and its `SHA256SUMS` and `VERSION`.

Before building the app, fetch the on-phone models once (about 105 MB, checked against pinned checksums, not committed): `./scripts/fetch-models.sh`. Without them the path screen says the checks are not installed.

## How it fits

- The app supplies the camera, microphone, speaker, screens and vibration.
- [VoAI-core](https://github.com/Saketh-77/VoAI-core) decides what to do and say.
- The server in [voice-for-eyes](https://github.com/sowmya-dev/voice-for-eyes) holds the service keys ([API contract](https://github.com/sowmya-dev/voice-for-eyes/blob/main/docs/api/contract.md)).

See the [architecture diagrams](docs/architecture/c4.md).

## Which server the app calls

| Setting | File | In git |
|---|---|---|
| `VOAI_SERVER_HOST` | [`Config/Server.xcconfig`](Config/Server.xcconfig) | Yes. Change it here if the server moves |
| `VOAI_APP_TOKEN` | `Config/Secrets.xcconfig` (copy `Secrets.example.xcconfig`) | Never. The server's owner gives it out |

**The token is shared only with development builds** (Run from Xcode, on a phone you hold). A release or distributed build carries none, so it cannot use the server. **Never commit the token to git, anywhere:** not in a file, a test, a log, an issue or a commit message.

How the server is deployed: [voice-for-eyes, "Deploy to a server"](https://github.com/sowmya-dev/voice-for-eyes#deploy-to-a-server).
