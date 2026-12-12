// Which aim cue the sensors ask for (haptics D3, D5, D6). The names are the core's.
import CoreGraphics

/// `tilt`: degrees from lying flat, facing down. `box`: where the printed text is, 0 to 1. `nil`: nothing to feel.
public func aimCue(tilt: Double?, box: CGRect?) -> String? {
    // Past 45° the phone is held upright over a strip in the hand, which is not a fault.
    if let tilt, tilt > 15, tilt <= 45 { return "tilted" }
    guard let box else { return nil }
    let size = max(box.width, box.height)
    // shortcut: first guesses for the limits; tune on the phone.
    if size < 0.2 || size > 0.85 { return "distance" }
    if abs(box.midX - 0.5) > 0.15 || abs(box.midY - 0.5) > 0.15 { return "move" }
    return "centred"
}

/// Whether a photo is one the person is lining up. The core also takes follow-up photos while reading (`followUp`),
/// silent re-checks on an answer screen and one after a countdown; those are taken at once.
public func aimsBefore(screen: String?, followUp: Bool) -> Bool {
    !followUp && ["reading", "5", "5b"].contains(screen ?? "")
}
