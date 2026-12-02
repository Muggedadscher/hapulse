import Foundation

/// A short-lived notice (a failed service call): a translation key with its values, shown in the UI language
/// (`Toast` of the web's toastStore).
public struct Notice: Identifiable, Equatable, Sendable {
    public let id: Int
    public let key: String
    public let vars: [String: String]

    public init(id: Int, key: String, vars: [String: String] = [:]) {
        self.id = id
        self.key = key
        self.vars = vars
    }
}

/// The rules of the web's toastStore: at most three at a time, a notice that is already visible is not stacked again
/// (a slider can fail many times per second), each one leaves after six seconds.
public enum Notices {
    public static let visible: Duration = .seconds(6)
    public static let max = 3

    /// The list after pushing `notice`, or nil when the same notice is already visible.
    public static func push(_ list: [Notice], _ notice: Notice) -> [Notice]? {
        if list.contains(where: { $0.key == notice.key && $0.vars == notice.vars }) { return nil }
        return Array((list + [notice]).suffix(max))
    }

    /// `serviceErrorMessage` of the web: Home Assistant's own message, else a fixed text.
    public static func message(_ error: any Error) -> String {
        (error as? HAError)?.message ?? "unknown error"
    }

    /// The notice for a failed service call: "not connected" when nothing was sent, else Home Assistant's reason.
    public static func failure(_ domain: String, _ service: String, _ error: any Error) -> (key: String, vars: [String: String]) {
        if let e = error as? HAError, e == .notConnected { return ("toast.notConnected", [:]) }
        return ("toast.serviceFailed", ["domain": domain, "service": service, "message": message(error)])
    }
}

/// What the connection banner says (`showBanner` of the web's AppLayout).
public enum ConnectionBanner: Equatable, Sendable {
    /// The connection was lost; the client is trying again.
    case reconnecting

    /// The banner after `status`, given whether the connection is currently counted as lost. A lost connection stays
    /// lost while the client connects again; a deliberate stop (app in the background) and the first connect show
    /// nothing.
    public static func next(lost: Bool, _ status: HAConnectionStatus) -> Bool {
        switch status {
        case .disconnected: true
        case .connecting: lost
        case .connected, .idle, .authFailed: false
        }
    }
}
