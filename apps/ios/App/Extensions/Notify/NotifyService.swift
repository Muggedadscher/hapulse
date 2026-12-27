import Foundation
import HAPulsePush
import UserNotifications

/// Before iOS shows a notification with a picture: fetches it from the house, straight from the service, never through
/// Apple. Where the house cannot be reached the notification comes without it and says so.
final class NotifyService: UNNotificationServiceExtension {
    private let delivery = Delivery()

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        guard let note = PushNote.read(request.content.userInfo), let url = note.pictureURL(),
              let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return contentHandler(request.content) }
        delivery.start(content, note, contentHandler)
        // a ring waits for nobody: late is worse than without a picture
        let load = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let task = URLSession.shared.downloadTask(with: load) { [delivery] file, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            delivery.finish(ok ? file : nil)
        }
        delivery.task = task
        task.resume()
    }

    /// iOS waits no longer.
    override func serviceExtensionTimeWillExpire() { delivery.finish(nil) }
}

/// Hands the notification over exactly once, whoever is first: the picture or iOS's patience.
private final class Delivery: @unchecked Sendable {
    private let lock = NSLock()
    private var open: (content: UNMutableNotificationContent, note: PushNote, handler: (UNNotificationContent) -> Void)?
    var task: URLSessionTask? {
        get { lock.withLock { loading } }
        set { lock.withLock { loading = newValue } }
    }
    private var loading: URLSessionTask?

    func start(_ content: UNMutableNotificationContent, _ note: PushNote, _ handler: @escaping (UNNotificationContent) -> Void) {
        lock.withLock { open = (content, note, handler) }
    }

    func finish(_ file: URL?) {
        lock.lock()
        let mine = open
        open = nil
        let loading = loading
        lock.unlock()
        guard let mine else { return }
        if let picture = file.flatMap(attachment) {
            mine.content.attachments = [picture]
        } else {
            loading?.cancel()
            if let text = mine.note.noPicture { mine.content.body = text }
        }
        mine.handler(mine.content)
    }

    /// iOS goes by the file's extension, and takes the file away with it.
    private func attachment(_ file: URL) -> UNNotificationAttachment? {
        let named = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        guard (try? FileManager.default.moveItem(at: file, to: named)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "picture", url: named)
    }
}
