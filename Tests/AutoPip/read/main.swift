import AppKit
import CoreText

// Apple's own text reader on a drawn timing tower, at several video qualities. Runs on a Mac:
// W=PitWall/Features/Watch; swiftc -O $W/PictureReader.swift $W/BroadcastCue.swift $W/CommentaryCue.swift $W/TowerMatch.swift Tests/PictureReader/main.swift -o /tmp/read && /tmp/read
let rows = "LEC  VER3.4 HAM1.9 ANT1.6 RUS2.6 NOR0.4 PIA6.5 LIN2.7 COL1.4 HUL2.7 BOR1.1 BEA0.6 GAS0.8 PER5.4 ALB1.1 SAI1.3 HIR0.6 HAD6.4 BOT2.3 LAW11.7".split(separator: " ").map { (String($0.prefix(3)), String($0.dropFirst(3))) }
let codes = Set(rows.map(\.0) + ["STR", "ALO"])
func picture() -> CGImage {
    let g = CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for i in 0..<160 { g.setFillColor(red: CGFloat((i * 37) % 97) / 97, green: CGFloat((i * 53) % 89) / 89, blue: CGFloat((i * 71) % 83) / 83, alpha: 1); g.fill(CGRect(x: (i * 131) % 1920, y: (i * 211) % 1080, width: 260, height: 170)) }
    g.setFillColor(red: 0.1, green: 0.1, blue: 0.13, alpha: 0.9); g.fill(CGRect(x: 91, y: 1080 - 1035, width: 246, height: 991))
    func put(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, right: Bool = false, color: NSColor = .white) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color]))
        let w = CTLineGetBoundsWithOptions(line, []).width
        g.textPosition = CGPoint(x: right ? x - w : x, y: 1080 - y); CTLineDraw(line, g)
    }
    put("LAP 14 / 71", 147, 165, 24)
    for (i, row) in rows.enumerated() {
        let y = CGFloat(205) + CGFloat(i) * 38.9
        put("\(i + 1)", 116, y, 20, right: true); put(row.0, 167, y, 22)
        g.setFillColor(red: 0.9, green: 0.5, blue: 0.1, alpha: 1); g.fillEllipse(in: CGRect(x: 130, y: 1080 - y, width: 26, height: 14))
        put(row.1.isEmpty ? "Interval" : "+" + row.1, 304, y, 21, right: true); put(i % 3 == 0 ? "M" : "S", 316, y, 15, color: .systemRed)
    }
    put("STR", 167, 205 + 20 * 38.9, 22, color: .gray); put("Out", 304, 205 + 20 * 38.9, 21, right: true, color: .gray)
    put("Lando", 505, 973, 22); put("NORRIS", 505, 1002, 30, color: .orange); put("McLAREN", 505, 1026, 17)
    return g.makeImage()!
}
let full = picture()
import Vision
try? FileManager.default.createDirectory(atPath: "shots", withIntermediateDirectories: true)
try? NSBitmapImageRep(cgImage: full).representation(using: .jpeg, properties: [.compressionFactor: 0.7])!.write(to: URL(fileURLWithPath: "shots/tower.jpg"))
for (label, cpu, level) in [("default", false, VNRequestTextRecognitionLevel.accurate), ("cpu", true, .accurate), ("fast", false, .fast)] {
    let r = VNRecognizeTextRequest(); r.recognitionLevel = level; r.recognitionLanguages = ["en-US"]; r.usesLanguageCorrection = false
    if cpu, let list = try? r.supportedComputeStageDevices[.main], let device = list.first(where: { if case .cpu = $0 { return true }; return false }) { r.setComputeDevice(device, for: .main) }
    do { try VNImageRequestHandler(cgImage: full, options: [:]).perform([r]); print("READ raw \(label): \((r.results ?? []).count) found, \((r.results ?? []).prefix(12).compactMap { $0.topCandidates(1).first?.string })") } catch { print("READ raw \(label) ERROR \(error)") }
}
for (width, quality) in [(1920, 0.7), (1920, 0.35), (1280, 0.7), (1280, 0.35), (854, 0.6), (640, 0.6)] {
    let height = width * 9 / 16
    let g = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.interpolationQuality = .high; g.draw(full, in: CGRect(x: 0, y: 0, width: width, height: height))
    let jpeg = NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: quality])!
    let image = NSBitmapImageRep(data: jpeg)!.cgImage!
    let began = Date()
    let reading = await PictureReader.gaps(in: image, codes: codes)
    let took = Date().timeIntervalSince(began)
    let cue = await PictureReader.recognize(image, lap: true)
    let right = rows.filter { Double($0.1) != nil && reading.gaps[$0.0] == Double($0.1) }.count
    let wrong = reading.gaps.filter { gap in rows.first { $0.0 == gap.key }.flatMap { Double($0.1) } != gap.value }
    print("READ \(width) quality \(quality): \(right)/19 gaps right, wrong \(wrong), lap \(cue?.lap ?? 0), caption \"\(cue?.caption.prefix(40) ?? "")\", \(Int(took * 1000)) ms")
}
