# VoAI-iOS

The iPhone app of [Voice for Eyes](https://github.com/sowmya-dev/voice-for-eyes), a voice assistant that reads medicine strips for blind and low-vision people.

**Status:** specs only ([openspec/changes/](openspec/changes/)). There is no app code yet.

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

How the server is deployed: [voice-for-eyes, "Deploy to a server"](https://github.com/sowmya-dev/voice-for-eyes#deploy-to-a-server).
