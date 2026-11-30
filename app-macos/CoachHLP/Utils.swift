import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

func fmtTime(_ seconds: Int) -> String {
    String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
}

func copyToClipboard(_ text: String) {
    #if os(macOS)
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
    #else
    UIPasteboard.general.string = text
    #endif
}

func openLeChat() {
    guard let url = URL(string: "https://chat.mistral.ai") else { return }
    #if os(macOS)
    NSWorkspace.shared.open(url)
    #else
    UIApplication.shared.open(url)
    #endif
}

func maskKey(_ key: String) -> String {
    guard !key.isEmpty else { return "(vide)" }
    let head = String(key.prefix(7))
    let tail = String(key.suffix(4))
    return "\(head)…\(tail)"
}

let heureFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f
}()

func dateFromHeure(_ s: String) -> Date {
    heureFormatter.date(from: s) ?? Date()
}

func heureString(_ d: Date) -> String {
    heureFormatter.string(from: d)
}

let dateHeureFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "fr_FR")
    f.dateStyle = .medium
    f.timeStyle = .short
    return f
}()
