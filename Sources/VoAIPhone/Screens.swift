// One screen per screen of the core's View. Every fact and sentence comes from the View or the core's screen text.
import SwiftUI
import VoAIKit
#if canImport(UIKit)
import UIKit
#endif

// docs/design/voai/tokens.css in voice-for-eyes
private let accent = Color(red: 0x5B / 255, green: 0x5B / 255, blue: 0xD6 / 255)
private let warning = Color(red: 0xB4 / 255, green: 0x53 / 255, blue: 0x09 / 255)

/// The whole app.
public struct VoAIScreen: View {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    public init() {}

    public var body: some View {
        VStack(spacing: 12) {
            header
            if cameraShown {
                CameraPreview(camera: model.camera)
                    .frame(maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay { AimArrow(way: model.aimArrow) }
                    .accessibilityLabel(text("cameraLabel"))
            }
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(model.notices.sorted(), id: \.self) { key in
                        Label(text(key), systemImage: "info.circle").font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    screen
                }
            }
            if !model.partial.isEmpty { Text(model.partial).foregroundStyle(.secondary) }
        }
        .padding()
        .tint(accent)
        .contentShape(Rectangle())
        .onTapGesture { model.wake() }
        .task { await model.run() }
        .task(id: phase) {
            if phase == .active { await model.appear() } else if phase == .background { model.disappear() }
        }
    }

    private var view: CoreView? { model.view }
    private var name: String { view?.screen ?? "1" }
    private var cameraShown: Bool { ["1", "reading", "5", "5b", "5c", "path"].contains(name) }

    private func text(_ key: String, _ values: [String: String] = [:]) -> String {
        values.reduce(model.strings[key] ?? "") { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
    }

    private var header: some View {
        HStack {
            Text("VoAI").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            if name != "1" {
                icon("arrow.backward", text("back")) { model.command("back") }
                icon("house", text("startOver")) { model.command("start over") }
            }
            icon("gearshape", text("settings")) { model.command("open settings") }
        }
    }

    private func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.title2).frame(width: 56, height: 56) }.accessibilityLabel(label)
    }

    private func big(_ title: String, filled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56) }
            .buttonStyle(.bordered)
            .tint(filled ? accent : .secondary)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title.bold()).multilineTextAlignment(.center).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
    }

    private func card(_ body: String) -> some View {
        Text(body).font(.title3).frame(maxWidth: .infinity, alignment: .leading).padding().background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 20))
    }

    private var microphone: some View {
        VStack(spacing: 8) {
            Button { model.microphone() } label: {
                Image(systemName: model.listening ? "mic.fill" : "mic").font(.system(size: 56)).frame(width: 140, height: 140).background(accent.opacity(0.15), in: Circle())
            }
            .accessibilityLabel(text("micLabel"))
            Text(text(model.resting ? "muted" : "waiting")).font(.headline)
        }
    }

    @ViewBuilder private var screen: some View {
        switch name {
        case "1":
            microphone
            big(model.pathWords("walk_on"), filled: false) { model.pathPress("walk_on") }
        case "1b":
            card("\(text("finishTitle"))\n\(text("finishBody"))")
            microphone
        case "reading":
            heading(text("reading"))
            card(text("readingHint"))
        case "2":
            heading(text("heardTitle"))
            card(view?.spoken ?? "")
            tiles
            microphone
        case "3":
            asked
            card(view?.spoken ?? "")
            tiles
            if view?.tiles != nil { Text(text("labelNote")).font(.footnote).foregroundStyle(.secondary) }
            risk
        case "4": alert
        case "5", "5b":
            heading(requestTitle ?? text(view?.final == true ? "checkTitle" : name == "5" ? "cantReadTitle" : "anotherSideTitle"))
            card(view?.spoken ?? "")
            if requestTitle == nil, view?.final != true {
                if let view, name == "5b" { Text(text("attemptOf", ["n": "\(view.attempt)", "max": "\(view.attempts)"])) }
                big(text("takePhoto")) { model.command("take photo") }
                big(text("comeBackLater"), filled: false) { model.command("later") }
            }
        case "5c":
            heading(text("holdStillTitle"))
            card(view?.spoken ?? "")
            if let countdown = view?.countdown { Text("\(countdown)").font(.system(size: 72, weight: .bold)) }
            card(text("photoHint"))
        case "5d":
            card("\(view?.spoken ?? "")\n\(text("pausedBody"))")
            big(text("continue")) { model.command("continue") }
            big(text("startOver"), filled: false) { model.command("start over") }
        case "6": settings
        case "path": path
        default: card(view?.spoken ?? "")
        }
    }

    /// The path screen (obstacle-alerts): the last warning large, the nearest hazard, and the two requests as buttons.
    @ViewBuilder private var path: some View {
        let path = view?.path
        // Names the screen until the first warning, so it is not taken for the home screen.
        if path?.said == nil {
            Label(model.sentence("path.walk_on"), systemImage: "figure.walk").font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)
        }
        if let said = path?.said {
            Text(said).font(.largeTitle.bold()).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.updatesFrequently)
        }
        if let nearest = path?.nearest {
            let arrow = ["left": "arrow.up.left", "right": "arrow.up.right"][nearest.side] ?? "arrow.up"
            Label("\(nearest.name) · \(Int(nearest.metres)) m", systemImage: arrow)
                .font(.title2.bold())
                .foregroundStyle(nearest.tier == "danger" ? warning : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(path?.said ?? nearest.name)
        }
        if path?.state == "hold", model.pathHeldWrong { card(model.sentence("path.hold")) }
        if path?.state == "paused" { card(model.sentence("path.hot")) }
        big(model.pathWords("look")) { model.pathPress("look") }
        big(model.pathWords("walk_off"), filled: false) { model.pathPress("walk_off") }
    }

    /// While counting, the title names what is asked for.
    private var requestTitle: String? {
        ["show_strip": "stripTitle", "one_strip": "oneStripTitle", "show_print": "printTitle", "count_clear_side": "clearSideTitle", "count_steady": "steadyTitle"][view?.cue ?? ""].map { text($0) }
    }

    @ViewBuilder private var asked: some View {
        if let asked = view?.asked { Text(text("youAsked", ["text": asked])).font(.subheadline).foregroundStyle(.secondary) }
    }

    @ViewBuilder private var alert: some View {
        let emergency = view?.tone == "emergency"
        asked
        VStack(alignment: .leading, spacing: 12) {
            Label(text(emergency ? "emergencyLabel" : "expiredLabel"), systemImage: "exclamationmark.triangle.fill").font(.title.bold()).foregroundStyle(warning)
            Text(view?.spoken ?? "").font(.title3.bold())
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(warning, lineWidth: 4))
        if let number = view?.dial { big(text("call108")) { model.call(number) } }
        if !emergency { Text(text("expiredNote")).font(.footnote).foregroundStyle(.secondary) }
        tiles
        risk
    }

    @ViewBuilder private var tiles: some View {
        if let tiles = view?.tiles {
            VStack(spacing: 8) {
                tile(text("nameTile"), tiles.name ?? text("notRead"))
                tile(text("expiryTile"), [tiles.expiry, tiles.expiryPrinted].compactMap { $0 }.joined(separator: " · "), otherwise: text("notRead"))
                tile(text("countTile"), tiles.count ?? text("notCounted"))
            }
        }
    }

    private func tile(_ title: String, _ value: String, otherwise: String = "") -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.isEmpty ? otherwise : value).font(.title3.bold())
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.secondary.opacity(0.4)))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var risk: some View {
        if view?.risk == true {
            card(text("riskQuestion"))
            big(text("yes")) { model.command("yes") }
            big(text("noRepeat"), filled: false) { model.command("no") }
        }
    }

    @ViewBuilder private var settings: some View {
        let speed = model.settings.speechRate
        card("\(text("speed")): \(speed.formatted())×")
        HStack {
            big(text("slower"), filled: false) { model.change { $0.speechRate = max(0.5, speed - 0.25) } }
            big(text("faster"), filled: false) { model.change { $0.speechRate = min(1.5, speed + 0.25) } }
        }
        big(text("hearSample"), filled: false) { model.hearSample() }
        toggle("cloudHelp", hint: "cloudHint", \.cloudHelp)
        toggle("torchAtStart", hint: "torchHint", \.torchAtStart)
    }

    private func toggle(_ title: String, hint: String, _ path: WritableKeyPath<AppSettings, Bool>) -> some View {
        Toggle(isOn: Binding(get: { model.settings[keyPath: path] }, set: { value in model.change { $0[keyPath: path] = value } })) {
            Text(text(title)).font(.headline)
            Text(text(hint)).font(.footnote)
        }
        .frame(minHeight: 56)
    }
}

#if canImport(UIKit)
import AVFoundation

private struct CameraPreview: UIViewRepresentable {
    let camera: Camera
    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }
    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        let layer = view.layer as! AVCaptureVideoPreviewLayer
        layer.session = camera.session
        layer.videoGravity = .resizeAspectFill
        return view
    }
    func updateUIView(_ view: Preview, context: Context) {}
}
#else
private struct CameraPreview: View {
    let camera: Camera
    var body: some View { Color.secondary.opacity(0.2) }
}
#endif

/// The way the medicine should move while aiming, drawn over the camera window (haptics D9). The voice says the
/// same, so the arrow is hidden from VoiceOver.
private struct AimArrow: View {
    let way: String?
    private static let symbols = ["left": "arrow.left", "right": "arrow.right", "up": "arrow.up", "down": "arrow.down",
                                  "closer": "arrow.up.left.and.arrow.down.right", "back": "arrow.down.right.and.arrow.up.left"]

    var body: some View {
        if let way, let symbol = Self.symbols[way] {
            Image(systemName: symbol)
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(.white)
                .padding(20)
                .background(.black.opacity(0.55), in: Circle())
                .accessibilityHidden(true)
        }
    }
}
