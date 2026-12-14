enum CaptureSetupStep: Int, CaseIterable {
    case screenAccess
    case shortcut

    init(resuming savedStep: Int) {
        self = Self(rawValue: savedStep) ?? (savedStep == 2 ? .shortcut : .screenAccess)
    }

    var previous: Self? { Self(rawValue: rawValue - 1) }
    var next: Self? { Self(rawValue: rawValue + 1) }
}
