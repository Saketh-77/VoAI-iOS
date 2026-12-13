/// A shortcut's request for a reading (open-by-voice), kept until the app can serve it.
@MainActor
public enum ReadRequest {
    public static var pending = false { didSet { if pending { arrived?() } } }
    static var arrived: (() -> Void)?
}

/// A shortcut's request for a look at the path (obstacle-alerts), kept until the app can serve it.
@MainActor
public enum LookRequest {
    public static var pending = false { didSet { if pending { arrived?() } } }
    static var arrived: (() -> Void)?
}
