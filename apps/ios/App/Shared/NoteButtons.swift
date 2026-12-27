import HAPulseKit
import HAPulsePush
import UserNotifications

/// The buttons of a notification as iOS shows them: the app registers them by kind, the large view replaces them with the
/// ones of this very notification (the doorbell's own quick replies).
enum NoteButtons {
    static func make(_ note: PushNote, _ l: Localizer) -> [UNNotificationAction] {
        PushAction.of(note).map { a in
            let options: UNNotificationActionOptions = switch a {
            // the door: the iPhone wants to be unlocked, then the app asks for Face ID once more
            case .open: [.foreground, .authenticationRequired]
            case .live, .show: .foreground
            case .reply, .take, .notToday: []
            }
            return UNNotificationAction(identifier: a.buttonID(note), title: PushWords.action(a, note, l), options: options,
                                        icon: UNNotificationActionIcon(systemImageName: PushWords.symbol(a, note)))
        }
    }

    /// Every kind, once with its buttons and once settled. A locked iPhone that hides previews still names what happened:
    /// "Rauch: Küche" must not read "Mitteilung". `ring`: this home's doorbell; the large view needs a moment to
    /// start, until then these are the buttons.
    static func categories(_ l: Localizer, ring: PushNote?) -> Set<UNNotificationCategory> {
        Set(PushNote.Kind.allCases.flatMap { kind -> [UNNotificationCategory] in
            var note = PushNote(kind: kind, id: "", at: 0)
            if kind == .ring, let ring {
                note = ring
            } else if kind == .ring {
                note.lockEntity = "lock"
                note.cameraId = "camera"
            }
            if kind.isDanger { note.areaId = "room" }
            var settled = note
            settled.done = true
            return [note, settled].map {
                UNNotificationCategory(identifier: $0.category, actions: make($0, l), intentIdentifiers: [], options: .hiddenPreviewsShowTitle)
            }
        })
    }
}
