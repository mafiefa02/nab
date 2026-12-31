import ServiceManagement

/// Whether Nab opens when the user logs in. macOS keeps the answer, and the user can change it there too.
enum LoginItem {
    enum State { case on, off, needsApproval }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    static func toggle() {
        do {
            switch state {
            case .on: try SMAppService.mainApp.unregister()
            case .off: try SMAppService.mainApp.register()
            case .needsApproval: SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            Alerts.show("Could not change “Launch at login”", error.localizedDescription)
        }
    }
}
