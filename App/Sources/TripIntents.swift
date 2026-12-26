import AppIntents

// The two actions for the CarPlay automations. They run in the app's own process, in the background, and show nothing: no result, no question,
// no error. What went wrong is written to the log and shown on the Home screen later.

struct StartTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Trip"
    static let description = IntentDescription("Starts recording a drive. Does nothing if a trip is already being recorded.")

    @MainActor func perform() async throws -> some IntentResult {
        let services = Services.shared, now = Date.now
        services.launch("the Start Trip action")
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: SetupStatus.startSeen)
        await services.recorder.waitForAccess()
        if services.recorder.start(.shortcut) { await services.recorder.waitForFirstFix(since: now) }
        return .result()
    }
}

struct EndTripIntent: AppIntent {
    static let title: LocalizedStringResource = "End Trip"
    static let description = IntentDescription("Ends the trip that is being recorded. If CarPlay comes back within 3 minutes, the same trip continues.")

    @MainActor func perform() async throws -> some IntentResult {
        let services = Services.shared
        services.launch("the End Trip action")
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: SetupStatus.endSeen)
        services.recorder.end(.shortcut)
        return .result()
    }
}

/// When the automations last ran. Shortcuts does not tell an app whether they exist, so this is the only proof.
enum SetupStatus {
    static let startSeen = "setup.start.seen", endSeen = "setup.end.seen"
}
