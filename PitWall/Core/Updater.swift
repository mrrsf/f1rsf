import SwiftUI

/// Checks f1rsf.web.app for a newer Pit Wall and offers a one-tap install (same as the install page's button).
@MainActor final class Updater: ObservableObject {
    static let shared = Updater()
    @Published var newVersion: String?
    @Published var dismissed: String?
    let manifest = "https://f1rsf.web.app/manifest.plist"
    var mine: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    func check() {
        Task {
            var r = URLRequest(url: URL(string: manifest + "?t=\(Int(Date().timeIntervalSince1970))")!)
            r.cachePolicy = .reloadIgnoringLocalCacheData
            guard let (d, _) = try? await URLSession.shared.data(for: r),
                  let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
                  let items = p["items"] as? [[String: Any]], let meta = items.first?["metadata"] as? [String: Any],
                  let v = meta["bundle-version"] as? String else { return }
            newVersion = v.compare(mine, options: .numeric) == .orderedDescending ? v : nil
            AppLog.add("update", "Installed \(mine), latest \(v)")
        }
    }

    func install() {
        let u = "itms-services://?action=download-manifest&url=" + (manifest.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? manifest)
        guard let url = URL(string: u) else { return }
        AppLog.add("update", "Installing \(newVersion ?? "?")")
        UIApplication.shared.open(url) { ok in
            guard ok else { AppLog.add("update", "ERROR couldn't start the install"); return }
            // iOS only replaces the app once it's no longer running: go to the Home Screen, then quit (same as Shir).
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                UIApplication.shared.perform(NSSelectorFromString("suspend"))
                try? await Task.sleep(nanoseconds: 800_000_000)
                exit(0)
            }
        }
    }
}

struct UpdateBanner: View {
    @ObservedObject var u = Updater.shared
    var body: some View {
        if let v = u.newVersion, u.dismissed != v {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill").font(.title2).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Update available").font(.subheadline.weight(.bold))
                    Text("Pit Wall \(v) – tap to install").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { u.dismissed = v } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).padding(6) }.buttonStyle(.plain)
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
            .contentShape(Rectangle())
            .onTapGesture { u.install() }
            .padding(.horizontal, 14).padding(.top, 6)
            .frame(maxWidth: 560)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
