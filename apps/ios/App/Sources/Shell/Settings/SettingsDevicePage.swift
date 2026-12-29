import HAPulseKit
import HAPulseUI
import SwiftUI

/// Settings → "Dieses Gerät" (iPad; web `DeviceSettings`): whether it hangs on the wall as a Wand-Display. A small iPad
/// shows what that means: it sleeps, or it is on with the door live.
struct SettingsDevicePage: View {
    @Environment(AppModel.self) private var model
    @Environment(DeviceMode.self) private var device

    var body: some View {
        let l = model.localizer
        PageScroll(readableWidth: 700) {
            VStack(alignment: .leading, spacing: 14) {
                WallPicture(on: device.wallDisplay)
                VStack(alignment: .leading, spacing: 8) {
                    HPListGroup {
                        SettingSwitchRow(title: l.t("device.settings.wallDisplay"), id: "hp.settings.device.wall", on: device.wallDisplay) {
                            device.wallDisplay = $0
                        } lead: { SettingIcon("lucide.monitor-smartphone") }
                    }
                    SettingFoot(l.t("device.settings.wallDisplayHint") + " " + l.t("settings.foot.device"))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.device")
    }
}

/// An iPad on a wall, asleep or awake with the doorbell's ring window (the door's own picture where there is one).
private struct WallPicture: View {
    let on: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(\.colorScheme) private var scheme
    @State private var door: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(colors: wall, startPoint: .top, endPoint: .bottom)
            screen
                .frame(width: 196, height: 134)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(8)
                .background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 15, y: 14)
        }
        .frame(height: 214)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .hpAnimation(.easeOut(duration: 0.7), value: on)
        .hpAnimation(.easeOut(duration: 0.4), value: door != nil)
        .accessibilityHidden(true)
        .task { await load() }
    }

    /// A painted wall, warm by day and dim at night: a picture, so no colour of the design system.
    private var wall: [Color] {
        scheme == .dark ? [Color(red: 0.165, green: 0.157, blue: 0.145), Color(red: 0.122, green: 0.114, blue: 0.106)]
            : [Color(red: 0.937, green: 0.918, blue: 0.89), Color(red: 0.89, green: 0.863, blue: 0.824)]
    }

    private var screen: some View {
        ZStack {
            Color(white: 0.11)
            if on {
                awake.transition(.opacity.combined(with: .scale(scale: 1.06)))
            } else {
                HPIcon("lucide.moon", size: 30, strokeWidth: 1.75).hpSymbolsFixed().foregroundStyle(Color(white: 0.36)).transition(.opacity)
            }
        }
    }

    private var awake: some View {
        ZStack {
            Color(white: 0.2)
            if let door {
                Image(uiImage: door).resizable().scaledToFill().frame(width: 196, height: 134).clipped()
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 4) {
                            HPBreathing(dot: 5, color: .liveDot, runs: on)
                            Text(model.localizer.t("doorbell.live")).font(.system(size: 8, weight: .semibold)).foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7).frame(height: 18)
                        .background(.black.opacity(0.35), in: Capsule())
                        .padding(7)
                    }
            } else {
                HPIcon("lucide.bell-ring", size: 30, strokeWidth: 1.75).hpSymbolsFixed().foregroundStyle(.white.opacity(0.8)).offset(y: -8)
            }
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 9) {
                Circle().fill(.white.opacity(0.35)).frame(width: 17, height: 17)
                Circle().fill(.glas(.switchOn)).frame(width: 17, height: 17)
                Circle().fill(.white.opacity(0.35)).frame(width: 17, height: 17)
            }
            .padding(.bottom, 8)
        }
    }

    private func load() async {
        guard let client = doorbell.sentinel(session),
              let camera = doorbell.found(session, locale: Locale(identifier: model.localizer.locale.rawValue)).lazy.compactMap(\.cameraId).first else { return }
        door = NvrPictures.last(camera, of: client)
        if let next = await NvrPictures.load(client.snapshotURL(camera: camera, bust: Date.now.timeIntervalSince1970 * 1000, width: 640), client) { door = next }
    }
}
