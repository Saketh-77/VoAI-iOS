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
    if abs(box.midX - 0.5) > 0.15 || abs(box.midY - 0.5) > 0.15 || aimCut(box: box) != nil { return "move" }
    return "centred"
}

/// Which way to move the medicine so the text fills the middle of the window (haptics D8). `box` is in Vision's
/// coordinates, from the bottom left. `nil`: it is where it should be. Directions are for the medicine, as the
/// core's guidance gives them: text on the left of the window means the strip should go right.
public func aimDirection(box: CGRect) -> String? {
    let size = max(box.width, box.height)
    if size < 0.2 { return "closer" }
    if size > 0.85 { return "back" }
    let across = box.midX - 0.5, upward = box.midY - 0.5
    guard max(abs(across), abs(upward)) > 0.15 else { return nil }
    if abs(across) >= abs(upward) { return across < 0 ? "right" : "left" }
    return upward > 0 ? "down" : "up"
}

/// Which way to move the medicine when its text runs off an edge of the window, so part of the strip is outside it
/// (haptics D9). Vision's coordinates, from the bottom left. `nil`: the text is whole in the window.
public func aimCut(box: CGRect) -> String? {
    let edge = 0.02 // shortcut: a first guess at "touching the edge"; tune on the phone.
    let left = box.minX < edge, right = box.maxX > 1 - edge, bottom = box.minY < edge, top = box.maxY > 1 - edge
    if (left && right) || (top && bottom) { return "back" }
    if left { return "right" }
    if right { return "left" }
    if top { return "down" }
    return bottom ? "up" : nil
}

/// Whether a photo is one the person is lining up. The core also takes follow-up photos while reading (`followUp`),
/// silent re-checks on an answer screen and one after a countdown; those are taken at once.
public func aimsBefore(screen: String?, followUp: Bool) -> Bool {
    !followUp && ["reading", "5", "5b"].contains(screen ?? "")
}
