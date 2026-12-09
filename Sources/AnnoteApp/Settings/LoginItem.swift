import Foundation
import ServiceManagement
import AnnoteCore

/// What Settings needs to know about "Open at login". The real one is `SystemLoginItem`. Checks use a fake, so they never touch the
/// user's real login items.
@MainActor protocol LoginItem: AnyObject {
    var state: LoginState { get }
    /// Nil on success. Otherwise the message to show, already written for the user.
    func set(_ on: Bool) -> String?
}

enum LoginState: Equatable {
    case on
    case off
    /// macOS registered it but the user has to allow it in System Settings, Login Items.
    case needsApproval
    /// The running copy is not a real app bundle (a `swift run` build), so macOS cannot add it.
    case unavailable
}

/// `SMAppService.mainApp` (macOS 13 and later, no entitlement).
/// ASSUMED, not run here: that registering shows no prompt on macOS 14 and later, that `.requiresApproval` is what an app gets when the
/// user has switched it off in Login Items, and that the bundle built by scripts/bundle.sh counts as a main app. A free Personal Team
/// signature may behave differently from a Developer ID one.
@MainActor final class SystemLoginItem: LoginItem {
    private var service: SMAppService { .mainApp }

    var state: LoginState {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return .unavailable }
        switch service.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        case .notRegistered, .notFound: return .off
        @unknown default: return .off
        }
    }

    func set(_ on: Bool) -> String? {
        if state == .unavailable { return Words.loginFailed }
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch { return Words.loginFailed }
        return state == .needsApproval && on ? Words.loginApprove : nil
    }
}
