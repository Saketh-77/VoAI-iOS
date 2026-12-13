// camera-and-reading: the torch in dim light.
import Testing
@testable import VoAIKit

@MainActor
struct LightTests {
    private final class Room {
        var level = 20.0
        var keep = false
        var switched: [Bool] = []
    }

    private func light(_ room: Room) -> Light {
        Light(brightness: { room.level }, torch: { room.switched.append($0) }, keep: { room.keep }, settle: .zero, linger: .milliseconds(50))
    }

    @Test func aDimRoomIsLitBeforeThePicturesAndTheLightGoesOffAfter() async throws {
        let room = Room(), light = light(room)
        await light.during { #expect(room.switched == [true]) }
        await light.during {} // a further photo: it stays lit
        #expect(room.switched == [true])
        try await Task.sleep(for: .milliseconds(300))
        #expect(room.switched == [true, false])
    }

    @Test func aBrightRoomIsLeftAlone() async throws {
        let room = Room()
        room.level = 120
        await light(room).during {}
        try await Task.sleep(for: .milliseconds(100))
        #expect(room.switched.isEmpty)
    }

    @Test func aLightAskedForAtStartStaysOn() async throws {
        let room = Room()
        room.keep = true
        await light(room).during {}
        try await Task.sleep(for: .milliseconds(300))
        #expect(room.switched == [true])
    }
}
