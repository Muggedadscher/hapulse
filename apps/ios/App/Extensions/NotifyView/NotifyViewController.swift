import HAPulseKit
import HAPulsePush
import SwiftUI
import UIKit
import UserNotifications
import UserNotificationsUI

/// The large view under a notification that is held: the door's picture, renewed while one looks, where it is wet and
/// where not, the next hours' rain with the open windows. The buttons below it are iOS's own, with this notification's
/// words (the doorbell's quick replies, the room's name).
final class NotifyViewController: UIViewController, UNNotificationContentExtension {
    private let model = NotifyModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: NotifyLargeView(model: model) { [weak self] height in
            guard let self, height != preferredContentSize.height else { return }
            preferredContentSize = CGSize(width: view.bounds.width, height: height)
        })
        host.view.backgroundColor = .clear
        host.sizingOptions = []
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// Also for a newer state of the same notification while it is open.
    func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        guard let note = PushNote.read(content.userInfo) else { return }
        model.show(note, picture: content.attachments.first.flatMap(Self.image))
        guard let l = model.localizer, let context = extensionContext else { return }
        // mostly the app has registered these very buttons; setting them again makes iOS fade the list
        let buttons = NoteButtons.make(note, l)
        if context.notificationActions.map(Self.look) != buttons.map(Self.look) { context.notificationActions = buttons }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        model.stop()
    }

    private static func look(_ a: UNNotificationAction) -> [String] { [a.identifier, a.title] }

    private static func image(_ a: UNNotificationAttachment) -> UIImage? {
        guard a.url.startAccessingSecurityScopedResource() else { return nil }
        defer { a.url.stopAccessingSecurityScopedResource() }
        return (try? Data(contentsOf: a.url)).flatMap(UIImage.init(data:))
    }
}

@MainActor
@Observable
final class NotifyModel {
    /// Reading the words takes a moment, and somebody is waiting for the view: only once, in the right language.
    private(set) var localizer: Localizer?
    private(set) var note: PushNote?
    private(set) var picture: UIImage?
    /// when the picture was taken; nil: it is the one of the ring and does not renew itself
    private(set) var takenAt: Date?
    @ObservationIgnored private var renewal: Task<Void, Never>?

    func show(_ note: PushNote, picture: UIImage?) {
        self.note = note
        let language = I18n.resolveLanguage(pref: "auto", haLanguage: nil, deviceLanguages: (note.locale.map { [$0] } ?? []) + Locale.preferredLanguages)
        if localizer?.locale != language { localizer = Localizer(locale: language) }
        if let picture { self.picture = picture }
        renewal?.cancel()
        guard note.done != true, let url = note.pictureURL(live: true) else { return }
        renewal = Task { [weak self] in
            while !Task.isCancelled {
                let next = await Self.load(url)
                if Task.isCancelled { return }
                if let next {
                    self?.picture = next.image
                    self?.takenAt = next.at
                } else {
                    // a standing picture must not look like a live one
                    self?.takenAt = nil
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() { renewal?.cancel() }

    private static func load(_ url: URL) async -> (image: UIImage, at: Date)? {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        guard let (data, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse,
              http.statusCode == 200, let image = await UIImage(data: data)?.byPreparingForDisplay() else { return nil }
        let ms = http.value(forHTTPHeaderField: "X-Taken-At").flatMap(Double.init)
        return (image, ms.map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date())
    }
}
