enum CaptureSetupStep: Int, CaseIterable {
    case screenAccess
    case shortcut

    init(resuming savedStep: Int) {
        self = Self(rawValue: savedStep) ?? (savedStep == 2 ? .shortcut : .screenAccess)
    }

    var previous: Self? { Self(rawValue: rawValue - 1) }
    var next: Self? { Self(rawValue: rawValue + 1) }
}

enum CaptureIntro {
    static func shouldPlay(firstRun: Bool, seen: Bool, savedStep: Int?, reduceMotion: Bool, voiceOver: Bool) -> Bool {
        guard !reduceMotion, !voiceOver else { return false }
        // Returning through Settings explicitly replays the welcome.
        return !firstRun || (!seen && savedStep == nil)
    }
}

enum PermissionAction {
    case granted, request, openSettings

    init(granted: Bool, alreadyAsked: Bool) {
        self = granted ? .granted : (alreadyAsked ? .openSettings : .request)
    }
}
