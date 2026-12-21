import SwiftUI

/// The app's full diagnostics log (like Shir's): network calls, live timing, replays, updates and app state.
/// Kept on the phone (last 3,000 lines, also saved to a file so it survives a restart). Settings > Diagnostics log.
final class AppLog: ObservableObject, @unchecked Sendable {
    static let shared = AppLog()
    @Published private(set) var lines: [String] = []
    private let lock = NSLock()
    private let max = 3000
    private let file: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("pitwall-log.txt")
    private let stamp: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd MMM HH:mm:ss.SSS"; return f }()

    private init() {
        if let s = try? String(contentsOf: file, encoding: .utf8) {
            lines = Array(s.split(separator: "\n", omittingEmptySubsequences: true).suffix(max).map(String.init))
        }
    }

    static func add(_ category: String, _ message: String) { shared.add(category, message) }

    func add(_ category: String, _ message: String) {
        lock.lock()
        let line = "\(stamp.string(from: Date()))  [\(category)] \(message)"
        lock.unlock()
        DispatchQueue.main.async {
            self.lines.append(line)
            if self.lines.count > self.max { self.lines.removeFirst(self.lines.count - self.max) }
            self.scheduleSave()
        }
    }

    private var saveTask: DispatchWorkItem?
    private func scheduleSave() {
        saveTask?.cancel()
        let text = lines.joined(separator: "\n")
        let url = file
        let w = DispatchWorkItem { try? text.write(to: url, atomically: true, encoding: .utf8) }
        saveTask = w
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2, execute: w)
    }

    func clear() { lines = []; try? FileManager.default.removeItem(at: file) }

    var text: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let device = "\(UIDevice.current.model) iOS \(UIDevice.current.systemVersion)"
        return "Pit Wall \(v) · \(device)\n" + lines.joined(separator: "\n")
    }
}

struct LogView: View {
    @ObservedObject var log = AppLog.shared
    @State private var filter = ""
    var body: some View {
        let shown = filter.isEmpty ? log.lines : log.lines.filter { $0.localizedCaseInsensitiveContains(filter) }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, l in
                        Text(l).font(.caption2.monospaced())
                            .foregroundStyle(l.contains("ERROR") || l.contains("failed") ? Theme.accent : .white.opacity(0.85))
                            .textSelection(.enabled).id(i)
                    }
                }
                .padding()
            }
            .onAppear { proxy.scrollTo(shown.count - 1, anchor: .bottom) }
        }
        .searchable(text: $filter, prompt: "Filter")
        .background(Theme.background)
        .navigationTitle("Diagnostics log")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: log.text) { Image(systemName: "square.and.arrow.up") }
                Menu {
                    Button("Copy all") { UIPasteboard.general.string = log.text }
                    Button("Clear", role: .destructive) { log.clear() }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
    }
}
