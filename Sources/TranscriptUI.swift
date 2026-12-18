// SPDX-License-Identifier: GPL-3.0-or-later
// Native Conversation: Viber's messages drawn as the Messages transcript, from Viber's own
// message data (Transcript.m). A plain list of SwiftUI rows: day headers, bubbles with the
// time inside, a tail on the last bubble of a run, sender names above runs in groups,
// "Forwarded" above and "Edited" under a bubble, photos and videos without a bubble, and
// the delivery status only under the last sent message. Taps and the message menu are
// Viber's own.
import SwiftUI
import UIKit
import ImageIO
import QuickLook

private struct PollOption: Hashable {
    let title: String
    let votes: Int
    let percent: String
    let progress: Double
    let mine: Bool
    let correct: Bool
}

private struct Message: Hashable {
    var id: String
    var section = 0
    var item = 0
    var outgoing = false
    var kind = "normal"       // normal, system, call, deleted, unsupported
    var type = ""             // Viber's message type: text, image, video, audio, sticker, file, ...
    var text = ""
    var time = ""
    var date: Date? = nil
    var state = ""
    var edited = false
    var forwarded = false
    var name = ""
    var showName = false
    var preview = ""
    var pixelSize = CGSize.zero
    var duration = 0.0
    var played: Double? = nil   // a voice message being played: seconds so far
    var file = ""
    var fileSize: Int64 = 0
    var content = ""          // a file message's file, once it is all there
    var progress = 0.0        // how far its download or upload is, 0 to 1
    var attachment = ""       // its file's state: "dowloading" (Viber's spelling), "complite", ...
    var member = ""
    // The message this one replies to.
    var replyUID = ""
    var replyName = ""
    var replyText = ""
    var replyType = 0
    var replyPreview = ""
    var replyMember = ""
    // Reactions, as tapbacks.
    var reactions: [String] = []
    var reactionCount = 0
    var reactionMine = false
    // Link preview.
    var linkTitle = ""
    var linkDomain = ""
    var linkThumb = ""
    // Poll.
    var poll: [PollOption] = []
    var pollVotes = 0
    var pollQuiz = false
    // Under a bot's reply.
    var canTranslate = false
    var translated = ""
    var hasRating = false
    var consentButton = ""
    var consentLegal = ""
    var consentLoading = false
    // Worked out here.
    var dayHeader: String? = nil
    var lastOfRun = true
    var status: String? = nil
}

private enum Kind { case text, media, sticker, audio, file, location, contact, poll, system, call, deleted, other }

private extension Message {
    init(row r: [String: Any]) {
        func s(_ k: String) -> String { r[k] as? String ?? "" }
        func b(_ k: String) -> Bool { (r[k] as? NSNumber)?.boolValue ?? false }
        func i(_ k: String) -> Int { (r[k] as? NSNumber)?.intValue ?? 0 }
        self.init(id: r["uid"] as? String ?? UUID().uuidString)
        section = i("section"); item = i("item"); outgoing = b("out")
        kind = r["kind"] as? String ?? "normal"; type = s("type")
        text = withEmoji(s("text")); time = s("time"); date = r["date"] as? Date; state = s("state")
        edited = b("edited"); forwarded = b("forwarded"); name = s("name"); showName = b("showName")
        preview = s("preview"); pixelSize = (r["size"] as? NSValue)?.cgSizeValue ?? .zero
        duration = (r["duration"] as? NSNumber)?.doubleValue ?? 0
        played = (r["played"] as? NSNumber)?.doubleValue
        file = s("file"); fileSize = (r["fileSize"] as? NSNumber)?.int64Value ?? 0
        content = s("content"); progress = (r["progress"] as? NSNumber)?.doubleValue ?? 0
        attachment = s("attachment"); member = s("member")
        replyUID = s("replyUID"); replyName = s("replyName"); replyText = withEmoji(s("replyText"))
        replyType = i("replyType"); replyPreview = s("replyPreview"); replyMember = s("replyMember")
        reactions = r["reactions"] as? [String] ?? []; reactionCount = i("reactionCount"); reactionMine = b("reactionMine")
        linkTitle = s("linkTitle"); linkDomain = s("linkDomain"); linkThumb = s("linkThumb")
        poll = (r["poll"] as? [[String: Any]] ?? []).map { o in
            PollOption(title: o["title"] as? String ?? "", votes: (o["votes"] as? NSNumber)?.intValue ?? 0,
                       percent: o["percent"] as? String ?? "", progress: (o["progress"] as? NSNumber)?.doubleValue ?? 0,
                       mine: (o["mine"] as? NSNumber)?.boolValue ?? false, correct: (o["correct"] as? NSNumber)?.boolValue ?? false)
        }
        pollVotes = i("pollVotes"); pollQuiz = b("pollQuiz")
        canTranslate = b("translate"); translated = withEmoji(s("translated")); hasRating = b("rating")
        consentButton = s("consentButton"); consentLegal = s("consentLegal").replacingOccurrences(of: "</?u>", with: "", options: .regularExpression); consentLoading = b("consentLoading")
    }

    var shape: Kind {
        switch kind {
        case "system": return .system
        case "call": return .call
        case "deleted": return .deleted
        case "unsupported" where text.isEmpty: return .other   // Viber marks some emoticon messages so
        default: break
        }
        if !poll.isEmpty { return .poll }
        let t = type.lowercased()
        if t.contains("sticker") { return .sticker }
        if t.contains("image") || t.contains("photo") || t.contains("picture") || t.contains("video") || t.contains("gif") { return preview.isEmpty ? .other : .media }
        if t.contains("audio") || t.contains("voice") || t.contains("ptt") { return .audio }
        if t.contains("location") { return preview.isEmpty ? .other : .location }
        if t.contains("file") || t.contains("document") { return .file }
        if t.contains("contact") { return .contact }
        if t.contains("text") || t.contains("url") || t.contains("link") || !text.isEmpty { return .text }
        return .other
    }
    var isVideo: Bool { type.lowercased().contains("video") }
    var downloading: Bool { attachment == "dowloading" || attachment == "downloading" }

    // A file on its way: coming in, or sent and not delivered to Viber yet.
    var transferring: Bool { shape == .file && (downloading || (outgoing && delivery == "Sending…")) }

    // The picture files the row draws.
    var pictures: [String] {
        var p = replyUID.isEmpty ? [] : [replyPreview]
        switch shape {
        case .media, .sticker, .location: p.append(preview)
        case .text where !linkTitle.isEmpty: p.append(linkThumb)
        default: break
        }
        return p.filter { !$0.isEmpty }
    }

    // Where a sent message got to, in Messages' words.
    var delivery: String {
        let s = state.lowercased()
        return s.contains("seen") || s.contains("read") ? "Read"
            : s.contains("deliver") ? "Delivered"
            : s.contains("pend") || s.contains("sending") ? "Sending…"
            : s.contains("fail") || s.contains("error") ? "Not Delivered"
            : "Sent"
    }

    // Where a tap on the row goes into Viber's bubble (0 top, 1 bottom), or nil when the tap
    // must stay in the transcript. The one list of forwarded taps, for the card, Transcript.m
    // and its dev op (UTranscriptTapPoint): photos and videos, voice messages (play and
    // pause), locations, files still to be downloaded and link cards, whose tap opens
    // something. Never calls (Viber would call back), polls (a tap
    // could vote), contacts (their card may have Call and Message buttons), system, rich,
    // unsupported or deleted messages (their buttons act), nor a sent message until it is
    // delivered (a tap on its file could send it again).
    var tapPoint: CGFloat? {
        guard kind == "normal", poll.isEmpty, !outgoing || delivery == "Delivered" || delivery == "Read" else { return nil }
        let t = type.lowercased()
        if t.contains("rich") || t.contains("pay") || t.contains("business") || t.contains("call") { return nil }
        switch shape {
        case .media, .audio, .location, .file: return 0.5
        case .text where !linkTitle.isEmpty: return 0.85   // the link card, under the text in Viber's bubble
        default: return nil
        }
    }

    // What the message is, in a word, for quotes and VoiceOver.
    var kindWord: String {
        switch shape {
        case .media: return isVideo ? "Video" : "Photo"
        case .sticker: return "Sticker"
        case .audio: return "Voice message"
        case .file: return file.isEmpty ? "File" : file
        case .location: return "Location"
        case .contact: return "Contact"
        case .poll: return pollQuiz ? "Quiz" : "Poll"
        case .deleted: return "Deleted message"
        default: return "Message"
        }
    }

    // A text that is nothing but its link, shown as the link's card alone.
    var linkOnly: Bool {
        guard !linkTitle.isEmpty, let d = linkDetector else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ms = d.matches(in: t, range: NSRange(t.startIndex..., in: t))
        return ms.count == 1 && ms[0].range.length == (t as NSString).length
    }
}

// Viber's reply metadata gives a type number when the original isn't loaded.
private func replyWord(_ type: Int) -> String {
    switch type {
    case 1: return "Photo"
    case 2: return "Voice message"
    case 3: return "Video"
    case 4: return "Sticker"
    case 5: return "Location"
    case 10: return "File"
    default: return "Message"
    }
}

// MARK: - Pieces

// Viber's own emoticons are written as (name) in the text; the common ones become emoji.
private let emoticons: [String: String] = [
    "smiley": "😊", "smile": "😊", "sad": "😢", "wink": "😉", "angry": "😠", "inlove": "😍", "yummi": "😋",
    "laugh": "😂", "surprised": "😮", "moa": "😘", "happy": "😄", "cry": "😭", "sick": "🤒", "shy": "😳",
    "teeth": "😁", "tongue": "😛", "money": "🤑", "devil": "😈", "angel": "😇", "cool": "😎", "confused": "😕",
    "heart": "❤️", "red_heart": "❤️", "purple_heart": "💜", "blue_heart": "💙", "green_heart": "💚",
    "yellow_heart": "💛", "black_heart": "🖤", "broken_heart": "💔", "like": "👍", "dislike": "👎",
    "thumbs_up": "👍", "thumbs_down": "👎", "ok": "👌", "victory": "✌️", "clap": "👏", "pray": "🙏",
    "flower": "🌸", "rose": "🌹", "fire": "🔥", "star": "⭐", "sun": "☀️", "moon": "🌙", "gift": "🎁",
    "cake": "🎂", "party": "🎉", "coffee": "☕", "beer": "🍺", "kiss": "💋", "hug": "🤗", "think": "🤔",
]
private let emoticonPattern = try? NSRegularExpression(pattern: "\\(([a-z_]+)\\)")
private let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

private func withEmoji(_ s: String) -> String {
    guard s.contains("("), let re = emoticonPattern else { return s }
    let ns = s as NSString
    var out = "", last = 0
    for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
        guard let e = emoticons[ns.substring(with: m.range(at: 1))] else { continue }
        out += ns.substring(with: NSRange(location: last, length: m.range.location - last)) + e
        last = m.range.location + m.range.length
    }
    return out + ns.substring(from: last)
}

private extension Notification.Name {
    static let transcriptPicture = Notification.Name("UTranscriptPicture")
}

// The rows' pictures, by file: read and scaled down to at most 720 px off the main thread,
// once per version of the file, and only when it has stopped changing (a file still being
// written is looked at again). Rows draw what is in the cache, and keep the place of one
// still coming; .transcriptPicture (with the path) says when a picture came in, or when one
// is no longer waited for.
private enum Pictures {
    private enum Found { case picture(UIImage, String), unreadable(String), changing(String), nothing }

    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 200
        return c
    }()
    private static let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .userInitiated
        return q
    }()
    // Main thread only, by path. A version is a file's size and change time.
    private static var cached: [String: String] = [:]       // the version in the cache
    private static var unreadable: [String: String] = [:]   // a version that didn't decode
    private static var changing: [String: String] = [:]     // a version seen while still being written
    private static var looking = Set<String>()
    private static var misses: [String: Int] = [:]          // looks in a row that found no picture

    static func image(_ path: String) -> UIImage? { path.isEmpty ? nil : cache.object(forKey: path as NSString) }

    // A missing picture is worth waiting for during a few looks.
    static func expected(_ path: String) -> Bool { misses[path, default: 0] < 4 }

    static func load(_ path: String) {
        guard !path.isEmpty, looking.insert(path).inserted else { return }
        let known = image(path) == nil ? nil : cached[path], bad = unreadable[path], last = changing[path]
        queue.addOperation {
            let found = Pictures.look(path, known: known, bad: bad, last: last)
            DispatchQueue.main.async { Pictures.finish(path, found) }
        }
    }

    private static func finish(_ path: String, _ found: Found) {
        looking.remove(path)
        let waited = expected(path)
        var came = false
        switch found {
        case let .picture(img, version):
            cache.setObject(img, forKey: path as NSString)
            cached[path] = version
            changing[path] = nil
            came = true
        case let .unreadable(version): unreadable[path] = version   // tried again once the file changes
        case let .changing(version): changing[path] = version
        case .nothing: break
        }
        misses[path] = image(path) == nil ? misses[path, default: 0] + 1 : nil
        if came || waited != expected(path) { NotificationCenter.default.post(name: .transcriptPicture, object: path) }
    }

    // Off the main thread: the file's picture, unless this version of it is known already.
    private static func look(_ path: String, known: String?, bad: String?, last: String?) -> Found {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (a[.size] as? NSNumber)?.int64Value, size > 0 else { return .nothing }
        let date = a[.modificationDate] as? Date
        let version = "\(size)@\(date?.timeIntervalSince1970 ?? 0)"
        if version == known || version == bad { return .nothing }
        if version != last, let date, Date().timeIntervalSince(date) < 2 { return .changing(version) }
        guard let img = decode(path) else { return .unreadable(version) }
        return .picture(img, version)
    }

    private static func decode(_ path: String) -> UIImage? {
        if let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                kCGImageSourceCreateThumbnailWithTransform: true,
                                                                kCGImageSourceShouldCacheImmediately: true,
                                                                kCGImageSourceThumbnailMaxPixelSize: 720] as CFDictionary) {
            return UIImage(cgImage: cg)
        }
        let whole = UIImage(contentsOfFile: path)
        return whole?.preparingForDisplay() ?? whole
    }
}

private func clock(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0, seconds < 1e7 else { return "0:00" }
    let s = Int(seconds.rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
}

// MARK: Colors

private func accentUI() -> UIColor { UAccentColorFor(UAccentID() ?? "viber") ?? .systemBlue }

// The bubble color of sent messages, what is drawn on it, and the accent for links and poll
// bars on gray bubbles: Theme.m's colors, looked up again each time they resolve, so a new
// accent shows at once.
private let accentFill = Color(uiColor: UIColor { accentUI().resolvedColor(with: $0) })
private let onAccent = Color(uiColor: UIColor { UOnAccentColor().resolvedColor(with: $0) })
private let accentText = Color(uiColor: UIColor { UAccentTextColor().resolvedColor(with: $0) })

private func ink(_ m: Message) -> Color { m.outgoing ? onAccent : .primary }
private func faint(_ m: Message) -> Color { m.outgoing ? onAccent.opacity(0.9) : Color.primary.opacity(0.6) }

// Messages' bubble: 18 pt continuous corners and, on the last bubble of a run, a tail at
// the bottom outer corner.
private struct BubbleShape: Shape {
    var outgoing: Bool
    var tail: Bool

    func path(in r: CGRect) -> Path {
        // Drawn for an outgoing bubble and mirrored for incoming ones, so the tail and the
        // rounded rectangle keep the same winding and fill as one shape.
        var p = Path(roundedRect: r, cornerRadius: 18, style: .continuous)
        if tail {
            let x = r.maxX, y = r.maxY
            p.move(to: CGPoint(x: x - 16, y: y - 10))
            p.addLine(to: CGPoint(x: x - 2, y: y - 18))
            p.addCurve(to: CGPoint(x: x + 5, y: y), control1: CGPoint(x: x, y: y - 8), control2: CGPoint(x: x + 1, y: y - 2))
            p.addCurve(to: CGPoint(x: x - 14, y: y - 4), control1: CGPoint(x: x - 4, y: y + 0.5), control2: CGPoint(x: x - 10, y: y - 1))
            p.closeSubpath()
        }
        guard !outgoing else { return p }
        return p.applying(CGAffineTransform(translationX: r.midX, y: 0).scaledBy(x: -1, y: 1).translatedBy(x: -r.midX, y: 0))
    }
}

// A file's symbol: the document, an arrow while it is still to be downloaded, or a ring that
// fills while it is on its way.
private struct FileIcon: View {
    let m: Message
    @ScaledMetric(relativeTo: .title2) private var side = 26.0

    var body: some View {
        Group {
            if m.transferring {
                ZStack {
                    Circle().stroke(.primary.opacity(0.25), lineWidth: 3)
                    Circle().trim(from: 0, to: max(0.03, m.progress))
                        .stroke(.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(2)
            } else {
                Image(systemName: m.content.isEmpty ? "arrow.down.circle" : "doc.fill").font(.title2)
            }
        }
        .frame(width: side, height: side)
    }
}

// Quick Look on a message's file. Viber stores files under names of its own, so the viewer
// gets a link with the name the file was sent under, which also tells its type.
private final class FileViewer: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
    private let folder: URL
    private let url: URL
    private static var open: FileViewer?   // the data source is weak in Quick Look

    private init?(path: String, name: String) {
        let fm = FileManager.default
        let from = URL(fileURLWithPath: path)
        folder = fm.temporaryDirectory.appendingPathComponent("unslop-file-\(UUID().uuidString)", isDirectory: true)
        let clean = (name as NSString).lastPathComponent
        url = folder.appendingPathComponent(clean.isEmpty || clean == "/" || clean.hasPrefix(".") ? from.lastPathComponent : clean)
        super.init()
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            do { try fm.linkItem(at: from, to: url) } catch { try fm.copyItem(at: from, to: url) }
        } catch {
            try? fm.removeItem(at: folder)
            return nil
        }
    }

    static func show(_ path: String, name: String, over host: UIViewController) -> Bool {
        guard host.presentedViewController == nil, let v = FileViewer(path: path, name: name) else { return false }
        let ql = QLPreviewController()
        ql.dataSource = v
        ql.delegate = v
        open = v
        host.present(ql, animated: true)
        return true
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    // View only: an edit would change Viber's own copy through the link.
    func previewController(_ controller: QLPreviewController, editingModeFor item: QLPreviewItem) -> QLPreviewItemEditingMode { .disabled }
    func previewControllerDidDismiss(_ controller: QLPreviewController) {
        try? FileManager.default.removeItem(at: folder)
        if Self.open === self { Self.open = nil }
    }
}

// A voice message's length, or while it plays the time left, counted on between reloads.
private struct VoiceClock: View {
    let duration: Double
    let played: Double?
    @State private var since = Date()

    var body: some View {
        Group {
            if let played {
                TimelineView(.periodic(from: since, by: 0.5)) { t in
                    Text(clock(max(0, duration - played - max(0, t.date.timeIntervalSince(since)))))
                }
            } else {
                Text(clock(duration))
            }
        }
        .font(.subheadline.monospacedDigit())
        .onChange(of: played) { _ in since = Date() }
    }
}

// The time inside a bubble: the text keeps room for it on its last line.
private struct TimedText: View {
    let m: Message
    let text: String

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Text(shown)
                .font(.body)
                .foregroundStyle(ink(m))
                .tint(m.outgoing ? onAccent : accentText)
            Text(m.time)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(faint(m))
                .accessibilityHidden(true)
        }
    }

    private var shown: AttributedString {
        var a = AttributedString(text)
        if let d = linkDetector {
            for x in d.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = x.url, let r = Range(x.range, in: text),
                      let lo = AttributedString.Index(r.lowerBound, within: a),
                      let hi = AttributedString.Index(r.upperBound, within: a) else { continue }
                a[lo..<hi].link = url
                a[lo..<hi].underlineStyle = .single
            }
        }
        var room = AttributedString("   " + m.time)
        room.font = Font.caption2.weight(.semibold)
        room.foregroundColor = Color.clear
        a.append(room)
        return a
    }
}

private struct Bubble<Content: View>: View {
    let m: Message
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(BubbleShape(outgoing: m.outgoing, tail: m.lastOfRun)
                .fill(m.outgoing ? AnyShapeStyle(accentFill) : AnyShapeStyle(Color(.systemGray5))))
    }
}

private struct BubbleFrame: PreferenceKey {
    static var defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let n = nextValue()
        if n != .zero { value = n }
    }
}

private struct MessageRow: View {
    let m: Message
    var pictures: [String: UIImage] = [:]   // the row's pictures that are in, by file
    var awaited: Set<String> = []           // still coming: a sticker's or a link card's place is kept
    var onQuote: (String) -> Void = { _ in }
    var onFooter: (Int) -> Void = { _ in }
    var onFrame: (CGRect) -> Void = { _ in }
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var emojiSize: CGFloat = 48
    private let mediaWidth: CGFloat = 240

    var body: some View {
        VStack(alignment: m.outgoing ? .trailing : .leading, spacing: 2) {
            if let day = m.dayHeader {
                Text(dayLine(day))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            switch m.shape {
            case .system, .call:
                centered
            default:
                message
                if !m.consentButton.isEmpty { consent } else if m.canTranslate || m.hasRating { footer }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, m.lastOfRun ? 10 : 2)   // Messages: 2 pt inside a run, about 10 between runs
        .coordinateSpace(name: "row")
        .onPreferenceChange(BubbleFrame.self) { onFrame($0) }
    }

    private func dayLine(_ day: String) -> AttributedString {
        var d = AttributedString(day)
        d.font = Font.caption2.weight(.semibold)
        guard !m.time.isEmpty else { return d }
        d.append(AttributedString(" " + m.time))
        return d
    }

    private var message: some View {
        VStack(alignment: m.outgoing ? .trailing : .leading, spacing: 2) {
            if m.showName && !m.outgoing && !m.name.isEmpty {
                Text(m.name).font(.caption).foregroundStyle(.secondary).padding(.leading, 12)
            }
            if m.forwarded {
                Label("Forwarded", systemImage: "arrowshape.turn.up.right.fill")
                    .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 12)
            }
            if !m.replyUID.isEmpty { quote }
            HStack(spacing: 0) {
                if m.outgoing { Spacer(minLength: 60) }
                content
                    .background(GeometryReader { g in
                        Color.clear.preference(key: BubbleFrame.self, value: g.frame(in: .named("row")))
                    })
                    .overlay(alignment: m.outgoing ? .topLeading : .topTrailing) {
                        if !m.reactions.isEmpty { tapback.offset(x: m.outgoing ? -14 : 14, y: -16) }
                    }
                if !m.outgoing { Spacer(minLength: 60) }
            }
            .padding(.top, m.reactions.isEmpty ? 0 : 14)
            if !m.translated.isEmpty {
                Text(m.translated).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 12)
            }
            if m.edited {
                Text("Edited").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 12)
            }
            if let status = m.status {
                Text(status).font(.caption2.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(m.tapPoint != nil || !m.content.isEmpty ? .isButton : [])   // a tap opens something
        .accessibilityActions {
            if !m.replyUID.isEmpty { Button("Show Original Message") { onQuote(m.replyUID) } }
        }
    }

    // Viber's question before it translates: what is sent, and a button to go on.
    private var consent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { onFooter(3) } label: {
                Group {
                    if m.consentLoading { ProgressView() } else { Text(m.consentButton) }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(m.consentLoading)
            if !m.consentLegal.isEmpty {
                Text(m.consentLegal).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.top, 4)
    }

    // A bot reply's Translate button and thumbs, which press Viber's own.
    private var footer: some View {
        HStack(spacing: 8) {
            if m.canTranslate {
                Button { onFooter(0) } label: { Label("Translate", systemImage: "translate") }
            }
            if m.hasRating {
                Button { onFooter(1) } label: { Image(systemName: "hand.thumbsup") }
                    .accessibilityLabel("Good Response")
                Button { onFooter(2) } label: { Image(systemName: "hand.thumbsdown") }
                    .accessibilityLabel("Bad Response")
            }
        }
        .font(.footnote)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(.secondary)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: m.outgoing ? .trailing : .leading)
    }

    // Everything VoiceOver says for one message, in reading order.
    private var spoken: String {
        var p: [String] = [m.outgoing ? "You" : m.name]
        if m.forwarded { p.append("Forwarded") }
        if !m.replyUID.isEmpty { p.append(["Reply to \(m.replyName)", m.replyText].filter { !$0.isEmpty }.joined(separator: ", ")) }
        switch m.shape {
        case .text, .other: break
        case .audio: p.append("Voice message, \(clock(m.duration))\(m.played == nil ? "" : ", Playing")")
        case .media where m.isVideo && m.duration > 0: p.append("Video, \(clock(m.duration))")
        default: p.append(m.kindWord)
        }
        if !m.text.isEmpty && m.shape != .deleted && !(m.shape == .text && m.linkOnly) { p.append(m.text) }
        if !m.linkTitle.isEmpty { p.append("Link, \(m.linkTitle)\(m.linkDomain.isEmpty ? "" : ", " + m.linkDomain)") }
        for o in m.poll { p.append("\(o.title), \(o.percent.isEmpty ? "\(o.votes) votes" : o.percent)\(o.mine ? ", your vote" : "")") }
        if m.reactionCount > 0 {
            p.append("Reactions: \(m.reactions.joined(separator: " "))\(m.reactionCount > 1 ? ", \(m.reactionCount)" : "")")
        }
        if !m.translated.isEmpty { p.append("Translation, \(m.translated)") }
        p.append(m.time)
        if m.edited { p.append("Edited") }
        if let s = m.status { p.append(s) }
        return spokenList(p)
    }

    // Messages' tapback: the reactions in a small badge on the bubble's top outer corner.
    private var tapback: some View {
        HStack(spacing: 1) {
            ForEach(Array(m.reactions.prefix(3).enumerated()), id: \.offset) { Text($0.element).font(.footnote) }
            if m.reactionCount > 1 {
                Text("\(m.reactionCount)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(m.reactionMine ? onAccent : Color.secondary)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Capsule().fill(m.reactionMine ? AnyShapeStyle(accentFill) : AnyShapeStyle(Color(.systemGray5))))
        .overlay(Capsule().stroke(Color(.systemBackground), lineWidth: 2))
        .accessibilityHidden(true)
    }

    // The message this one replies to, above the bubble.
    private var quote: some View {
        Button { onQuote(m.replyUID) } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color.secondary.opacity(0.5)).frame(width: 3)
                if let img = pictures[m.replyPreview] {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.replyName.isEmpty ? "Reply" : m.replyName).font(.caption.weight(.semibold)).foregroundStyle(.primary)
                    Text(m.replyText.isEmpty ? replyWord(m.replyType) : m.replyText)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 280, alignment: m.outgoing ? .trailing : .leading)
        .padding(m.outgoing ? .leading : .trailing, 60)
    }

    @ViewBuilder private var centered: some View {
        HStack(spacing: 4) {
            if m.shape == .call { Image(systemName: "phone.fill") }
            Text(m.text.isEmpty ? (m.shape == .call ? "Call" : "") : m.text)
            if m.shape == .call && !m.time.isEmpty { Text(m.time) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // Side by side, or stacked at the accessibility text sizes.
    private var flow: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
    }

    private var stamp: some View {
        Text(m.time).font(.caption2.weight(.semibold)).foregroundStyle(faint(m))
    }

    @ViewBuilder private var content: some View {
        switch m.shape {
        case .text where bigEmoji:
            // Messages shows up to three emoji alone large, without a bubble.
            Text(m.text).font(.system(size: emojiSize))
        case .text:
            Bubble(m: m) {
                VStack(alignment: .leading, spacing: 8) {
                    if !m.linkTitle.isEmpty { linkCard }
                    if m.linkOnly {
                        stamp.frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        TimedText(m: m, text: m.text)
                    }
                }
            }
        case .media, .location:
            media
        case .sticker:
            if let img = pictures[m.preview] {
                Image(uiImage: img).resizable().scaledToFit().frame(width: 140, height: 140)
            } else if awaited.contains(m.preview) {
                Color.clear.frame(width: 140, height: 140)
            } else {
                Bubble(m: m) { line("face.smiling", "Sticker") }
            }
        case .audio:
            Bubble(m: m) {
                flow {
                    HStack(spacing: 8) {
                        // As wide as the wider symbol, so nothing moves when it changes.
                        Image(systemName: "pause.fill").hidden()
                            .overlay { Image(systemName: m.played == nil ? "play.fill" : "pause.fill") }
                        Image(systemName: "waveform").font(.title3)
                        VoiceClock(duration: m.duration, played: m.played)
                    }
                    stamp
                }
                .foregroundStyle(ink(m))
            }
        case .file:
            Bubble(m: m) {
                flow {
                    HStack(spacing: 10) {
                        FileIcon(m: m)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.file.isEmpty ? "File" : m.file).font(.subheadline.weight(.medium))
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            if m.fileSize > 0 {
                                Text(ByteCountFormatter.string(fromByteCount: m.fileSize, countStyle: .file)).font(.caption)
                                    .opacity(0.75)
                            }
                        }
                    }
                    stamp
                }
                .foregroundStyle(ink(m))
            }
        case .poll:
            Bubble(m: m) { pollCard }
        case .contact:
            Bubble(m: m) { line("person.crop.circle.fill", m.text.isEmpty ? "Contact" : m.text) }
        case .deleted:
            Bubble(m: m) { line("trash", "This message was deleted").italic() }
        default:
            Bubble(m: m) { TimedText(m: m, text: m.text.isEmpty ? "Message" : m.text) }
        }
    }

    private var bigEmoji: Bool {
        // Invisible marks Viber puts around emoticons (format characters, spaces) do not count.
        let scalars = m.text.unicodeScalars.filter {
            $0.properties.generalCategory != .format && !$0.properties.isWhitespace && $0.value != 0xFE0F
        }
        let visible = String(String.UnicodeScalarView(scalars))
        return !visible.isEmpty && visible.count <= 3 && m.replyUID.isEmpty
            && scalars.allSatisfy { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x238C) }
    }

    private func line(_ symbol: String, _ title: String) -> some View {
        flow {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title)
            }
            stamp
        }
        .font(.body)
        .foregroundStyle(ink(m))
    }

    // Messages' rich link: the page's picture, then its title and site.
    private var linkCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let img = pictures[m.linkThumb] {
                Image(uiImage: img).resizable().scaledToFill().frame(width: mediaWidth - 24, height: (mediaWidth - 24) * 0.52).clipped()
            } else if awaited.contains(m.linkThumb) {
                Color.clear.frame(width: mediaWidth - 24, height: (mediaWidth - 24) * 0.52)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(m.linkTitle).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                if !m.linkDomain.isEmpty {
                    Text(m.linkDomain).font(.caption).foregroundStyle(faint(m))
                }
            }
            .foregroundStyle(ink(m))
            .padding(10)
            .frame(width: mediaWidth - 24, alignment: .leading)
        }
        .background(m.outgoing ? AnyShapeStyle(Color.black.opacity(0.12)) : AnyShapeStyle(Color(.tertiarySystemFill)))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var pollCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(m.pollQuiz ? "Quiz" : "Poll", systemImage: "chart.bar.fill").font(.caption.weight(.semibold)).foregroundStyle(faint(m))
            if !m.text.isEmpty { Text(m.text).font(.headline) }
            ForEach(Array(m.poll.enumerated()), id: \.offset) { _, o in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if o.mine { Image(systemName: "checkmark.circle.fill") }
                        Text(o.title).font(.subheadline)
                        Spacer(minLength: 8)
                        Text(o.percent.isEmpty ? "\(o.votes)" : o.percent).font(.caption.monospacedDigit())
                    }
                    ProgressView(value: min(max(o.progress, 0), 1)).tint(m.outgoing ? onAccent : accentText)
                }
            }
            HStack {
                Text(m.pollVotes == 1 ? "1 vote" : "\(m.pollVotes) votes").font(.caption)
                Spacer()
                stamp
            }
        }
        .foregroundStyle(ink(m))
        .frame(width: mediaWidth - 24)
    }

    @ViewBuilder private var media: some View {
        let px = m.pixelSize
        let ratio = px.width > 0 && px.height > 0 ? min(max(px.height / px.width, 0.4), 1.6) : 0.75
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let img = pictures[m.preview] {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Rectangle().fill(Color(.systemGray5))
                }
            }
            .frame(width: mediaWidth, height: mediaWidth * ratio)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if m.isVideo {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 44))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.35))
                    .frame(width: mediaWidth, height: mediaWidth * ratio)
            }
            Text(m.isVideo && m.duration > 0 ? "\(clock(m.duration))  \(m.time)" : m.time)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(.black.opacity(0.5), in: Capsule())
                .padding(8)
        }
    }
}

// MARK: - The list

private final class TranscriptCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var messages: [String: Message] = [:]
    private var order: [String] = []
    private var bubbles: [String: CGRect] = [:]   // each message's bubble, in its cell
    private var inFlight: (id: String, since: Date)?   // the last sent message while Sending or Sent
    private var pending = false
    private var polling = true
    private var insets = UIEdgeInsets.zero
    private var refresh: Timer?
    private var sizeWatch: NSKeyValueObservation?
    private var lastOlder = Date.distantPast
    private var lastReload = Date.distantPast
    // Follows new messages at the bottom until the reader scrolls up.
    private var stickToEnd = true
    // Until the chat has settled on screen (or the reader scrolls), the transcript opens
    // where Viber's own list opened (the first unread message), and Viber's list is left
    // where it is, so opening a chat doesn't mark everything below as seen.
    private var settled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        var cfg = UICollectionLayoutListConfiguration(appearance: .plain)
        cfg.showsSeparators = false
        cfg.backgroundColor = .systemBackground
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: cfg))
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.delegate = self
        collection.contentInsetAdjustmentBehavior = .never
        collection.keyboardDismissMode = .interactive
        view.addSubview(collection)
        view.backgroundColor = .systemBackground

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let self, let m = self.messages[id] else { return }
            // Pictures not in yet (or whose file changed) are read off the main thread; the
            // row is drawn again when one comes in (pictureChanged).
            let files = m.pictures, awaited = self.awaited(m)
            files.forEach(Pictures.load)
            let pictures = Dictionary(files.compactMap { f in Pictures.image(f).map { (f, $0) } }, uniquingKeysWith: { a, _ in a })
            cell.contentConfiguration = UIHostingConfiguration {
                MessageRow(m: m, pictures: pictures, awaited: awaited,
                           onQuote: { [weak self] uid in self?.show(uid) },
                           onFooter: { [weak self] which in
                               guard let self, let viber = self.viber else { return }
                               UTranscriptFooterTap(viber, m.section, m.item, m.id, which)
                               self.settleViber()
                           },
                           onFrame: { [weak self] r in self?.bubbles[id] = r })
            }.margins(.all, 0).minSize(height: 0)   // list rows default to 44 pt, which pads one-line bubbles
            cell.backgroundConfiguration = .clear()
        }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { cv, ip, id in
            cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: id)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: .UTranscriptChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pictureChanged(_:)), name: .transcriptPicture, object: nil)
        // Rows measure themselves after they come in (pictures, link cards): stay at the end.
        sizeWatch = collection.observe(\.contentSize, options: [.old, .new]) { [weak self] cv, ch in
            guard let self, !cv.isTracking, ch.oldValue?.height != ch.newValue?.height else { return }
            if !self.settled { DispatchQueue.main.async { if !self.settled { self.placeLikeViber() } }; return }
            guard self.stickToEnd else { return }
            DispatchQueue.main.async { if self.stickToEnd { self.scrollToEnd(animated: false) } }
        }
        reload(scrollToEnd: true)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        refresh?.invalidate()
        if !settled {
            placeLikeViber()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, !self.settled else { return }
                self.placeLikeViber()
                self.settled = true
            }
        }
        // Delivery states and downloads change without list updates: look again every
        // 1.5 s while one is under way (for a limited time, see reload), and every 5 s
        // otherwise as a fallback for changes Viber makes without telling its list. Not
        // while the list scrolls.
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, self.view.window != nil, UIApplication.shared.applicationState == .active,
                  self.polling || Date().timeIntervalSince(self.lastReload) >= 5 else { return }
            self.reload(scrollToEnd: false)
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .default)
        refresh = t
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        refresh?.invalidate()
    }

    @objc private func changed(_ n: Notification) {
        guard let viber, let o = n.object as? UIViewController, !pending else { return }
        var p: UIViewController? = o
        while let x = p, x !== viber { p = x.parent }
        guard p != nil else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.pending = false
            self?.reload(scrollToEnd: false)
        }
    }

    // Called by Transcript.m with Viber's list insets (bars, the keyboard, reply and edit bars).
    private var syncLog: [String] = []

    @objc func unslopSync(withInsets value: NSValue) {
        let new = value.uiEdgeInsetsValue
        guard new != insets else { return }
        let atEnd = isAtEnd || stickToEnd
        syncLog = Array((syncLog + ["\(Int(new.bottom))\(atEnd ? "e" : "n")"]).suffix(8))
        insets = new
        collection.contentInset = new
        collection.verticalScrollIndicatorInsets = new
        if !settled { placeLikeViber() } else if atEnd { scrollToEnd(animated: false) }
        if let viber, viber.contentScrollView(for: .bottom) !== collection {
            viber.setContentScrollView(collection, for: [.top, .bottom])
        }
    }

    // Read by Transcript.m's syncCard: an empty chat keeps Viber's own empty-chat banner.
    @objc var unslopIsEmpty: Bool { order.isEmpty }

    private var isAtEnd: Bool {
        collection.contentOffset.y + collection.bounds.height - collection.adjustedContentInset.bottom >= collection.contentSize.height - 40
    }

    private func scrollToEnd(animated: Bool) {
        collection.layoutIfNeeded()
        let y = max(collection.contentSize.height + collection.adjustedContentInset.bottom - collection.bounds.height,
                    -collection.adjustedContentInset.top)
        if abs(collection.contentOffset.y - y) > 0.5 { collection.setContentOffset(CGPoint(x: 0, y: y), animated: animated) }
        if settled, let viber { UTranscriptViberToEnd(viber) }
    }

    // Opens the transcript where Viber's own list stands: its top visible message at the
    // same distance below the top, or the end when Viber's list is at its end.
    private func placeLikeViber() {
        guard let viber, !order.isEmpty else { return }
        collection.layoutIfNeeded()
        let pos = UTranscriptViberPosition(viber) as? [String: Any]
        let viberAtEnd = (pos?["atEnd"] as? NSNumber)?.boolValue ?? true
        var target: IndexPath?
        if !viberAtEnd, let s = (pos?["section"] as? NSNumber)?.intValue, let i = (pos?["item"] as? NSNumber)?.intValue {
            let uid = pos?["uid"] as? String
            let all = order.compactMap { messages[$0] }
            let hit = all.first(where: { uid != nil && viberUID($0) == uid }) ?? all.first(where: { $0.section == s && $0.item == i })
            if let hit { target = source.indexPath(for: hit.id) }
        }
        guard let ip = target else {
            stickToEnd = true
            scrollToEnd(animated: false)
            return
        }
        stickToEnd = false
        collection.scrollToItem(at: ip, at: .top, animated: false)
        collection.layoutIfNeeded()
        guard let a = collection.layoutAttributesForItem(at: ip) else { return }
        let dy = CGFloat((pos?["dy"] as? NSNumber)?.doubleValue ?? 0)
        let top = -collection.adjustedContentInset.top
        let bottom = max(collection.contentSize.height + collection.adjustedContentInset.bottom - collection.bounds.height, top)
        collection.contentOffset.y = min(max(a.frame.minY + top - dy, top), bottom)
    }

    // Viber scrolled its own list (its jump-to-bottom button): go where it went.
    @objc func unslopFollowViber() {
        guard !order.isEmpty else { return }
        settled = true
        guard let viber, let pos = UTranscriptViberPosition(viber) as? [String: Any] else { return }
        if (pos["atEnd"] as? NSNumber)?.boolValue ?? false {
            stickToEnd = true
            scrollToEnd(animated: !UIAccessibility.isReduceMotionEnabled)
        } else {
            settled = false
            placeLikeViber()
            settled = true
        }
    }

    // The quoted message, if it is loaded.
    private func show(_ uid: String) {
        guard let id = order.first(where: { $0 == uid }), let ip = source.indexPath(for: id) else { return }
        stickToEnd = false
        settled = true
        collection.scrollToItem(at: ip, at: .centeredVertically, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f
    }()

    private func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return Self.dayFormat.string(from: d)
    }

    // The row's pictures still to come and worth waiting for: for a few looks, or for as
    // long as Viber downloads the file.
    private func awaited(_ m: Message) -> Set<String> {
        Set(m.pictures.filter { Pictures.image($0) == nil && (m.downloading || Pictures.expected($0)) })
    }

    // Looks again, off the main thread, for pictures missing from the rows on screen and the
    // last few. True while one of them is worth polling for.
    private func lookForPictures() -> Bool {
        let ids = Set(collection.indexPathsForVisibleItems.compactMap { source.itemIdentifier(for: $0) } + order.suffix(3))
        var coming = false
        for m in ids.compactMap({ messages[$0] }) {
            for p in m.pictures where Pictures.image(p) == nil { Pictures.load(p) }
            if !awaited(m).isEmpty { coming = true }
        }
        return coming
    }

    // A picture came in, or one is no longer waited for: draw the rows that show it again.
    @objc private func pictureChanged(_ n: Notification) {
        guard let path = n.object as? String else { return }
        var snap = source.snapshot()
        let ids = order.filter { id in
            guard let m = messages[id], snap.indexOfItem(id) != nil else { return false }
            return m.preview == path || m.linkThumb == path || m.replyPreview == path
        }
        guard !ids.isEmpty else { return }
        snap.reconfigureItems(ids)
        source.apply(snap, animatingDifferences: false)
    }

    private func reload(scrollToEnd end: Bool) {
        guard let viber else { return }
        lastReload = Date()
        let rows = (UTranscriptRows(viber) as? [[String: Any]]) ?? []
        var list = rows.map(Message.init(row:))
        let cal = Calendar.current
        let byUID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let mine = list.first(where: { $0.outgoing && !$0.member.isEmpty })?.member
        // Day headers first: a run also ends where a new day starts.
        for i in list.indices {
            let prev = i > 0 ? list[i - 1] : nil
            if let d = list[i].date, prev?.date.map({ !cal.isDate($0, inSameDayAs: d) }) ?? true {
                list[i].dayHeader = dayTitle(d)
            }
        }
        for i in list.indices {
            let next = i + 1 < list.count ? list[i + 1] : nil
            let breaks = next == nil || next!.outgoing != list[i].outgoing || next!.dayHeader != nil
                || next!.kind != "normal" || (!next!.outgoing && next!.showName)
            list[i].lastOfRun = breaks
            // A reply names the quoted message the way the transcript shows it.
            if !list[i].replyUID.isEmpty {
                if let o = byUID[list[i].replyUID] {
                    list[i].replyName = o.outgoing ? "You" : (o.name.isEmpty ? list[i].replyName : o.name)
                    if list[i].replyText.isEmpty { list[i].replyText = o.shape == .text ? o.text : o.kindWord }
                    if list[i].replyPreview.isEmpty, [.media, .sticker, .location].contains(o.shape) { list[i].replyPreview = o.preview }
                } else if let mine, list[i].replyMember == mine {
                    list[i].replyName = "You"
                }
            }
        }
        // Messages shows where the last sent message got to, under it only. Polled fast while
        // it is on its way, for up to 2 minutes after it was sent (it can stay Sent for long
        // while the other phone is off), and while a picture on screen is coming; the rest
        // (Delivered to Read) is caught by the 5 s fallback.
        var sending = false
        if let last = list.lastIndex(where: { $0.outgoing && $0.kind == "normal" }) {
            let m = list[last]
            list[last].status = m.delivery
            if m.delivery == "Sending…" || m.delivery == "Sent" {
                if inFlight?.id != m.id { inFlight = (m.id, min(m.date ?? Date(), Date())) }
                sending = Date().timeIntervalSince(inFlight?.since ?? Date()) < 120
            } else {
                inFlight = nil
            }
        }
        defer {
            let coming = lookForPictures()
            polling = sending || coming || list.contains { $0.played != nil || $0.transferring }
        }
        // Keep ids unique even if Viber repeats one.
        var seen = Set<String>(), ids: [String] = [], next: [String: Message] = [:]
        for var m in list {
            while seen.contains(m.id) { m.id += "+" }
            seen.insert(m.id)
            ids.append(m.id)
            next[m.id] = m
        }
        let changedIDs = ids.filter { messages[$0] != next[$0] }
        guard ids != order || !changedIDs.isEmpty else { return }
        // Hosting hides the card while the chat is empty (Viber's banner shows instead).
        if ids.isEmpty != order.isEmpty { viber.view.setNeedsLayout() }
        let wasAtEnd = isAtEnd || order.isEmpty || stickToEnd
        let oldFirst = order.first, oldHeight = collection.contentSize.height, oldY = collection.contentOffset.y
        let appended = !order.isEmpty && ids.count > order.count && Array(ids.prefix(order.count)) == order
        messages = next
        let grewAtTop = oldFirst != nil && ids.first != oldFirst && ids.contains(oldFirst!)
        order = ids
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        snap.appendSections([0])
        snap.appendItems(ids, toSection: 0)
        snap.reconfigureItems(changedIDs.filter { snap.indexOfItem($0) != nil })
        // New messages slide in at the end, as in Messages.
        let animate = appended && wasAtEnd && !end && !UIAccessibility.isReduceMotionEnabled
        source.apply(snap, animatingDifferences: animate)
        if !settled {
            placeLikeViber()
        } else if end || wasAtEnd {
            scrollToEnd(animated: animate)
        } else if grewAtTop {
            // Older messages came in above: stay on the same message.
            collection.layoutIfNeeded()
            collection.contentOffset.y = oldY + collection.contentSize.height - oldHeight
        }
    }

    func scrollViewWillBeginDragging(_ sv: UIScrollView) { stickToEnd = false; settled = true }

    func scrollViewDidEndDecelerating(_ sv: UIScrollView) { if isAtEnd { stickToEnd = true; if let viber { UTranscriptViberToEnd(viber) } } }

    func scrollViewDidEndDragging(_ sv: UIScrollView, willDecelerate: Bool) {
        if !willDecelerate && isAtEnd { stickToEnd = true; if let viber { UTranscriptViberToEnd(viber) } }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if stickToEnd && !order.isEmpty { scrollToEnd(animated: false) }
    }

    func scrollViewDidScroll(_ sv: UIScrollView) {
        guard let viber, !order.isEmpty, sv.isTracking || sv.isDecelerating,
              sv.contentOffset.y < 400 - sv.adjustedContentInset.top, Date().timeIntervalSince(lastOlder) > 1 else { return }
        lastOlder = Date()
        UTranscriptLoadOlder(viber)
    }

    // Viber's uid for a row: ids made unique with a "+" suffix go back to the original.
    private func viberUID(_ m: Message) -> String {
        var s = Substring(m.id)
        while s.hasSuffix("+") { s = s.dropLast() }
        return String(s)
    }

    private func message(at ip: IndexPath) -> Message? {
        guard let id = source.itemIdentifier(for: ip) else { return nil }
        return messages[id]
    }

    func collectionView(_ cv: UICollectionView, contextMenuConfigurationForItemsAt ips: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let viber, let ip = ips.first, let m = message(at: ip), m.kind == "normal" || m.kind == "deleted" else { return nil }
        return UTranscriptMenu(viber, m.section, m.item, viberUID(m))
    }

    // The menu lifts the bubble alone, as in Messages.
    private func bubblePreview(_ ip: IndexPath) -> UITargetedPreview? {
        guard let cell = collection.cellForItem(at: ip), let id = source.itemIdentifier(for: ip),
              let r = bubbles[id], r.width > 1, r.height > 1 else { return nil }
        let p = UIPreviewParameters()
        p.visiblePath = UIBezierPath(roundedRect: r, cornerRadius: 18)
        p.backgroundColor = .clear
        return UITargetedPreview(view: cell.contentView, parameters: p)
    }

    func collectionView(_ cv: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
                        highlightPreviewForItemAt ip: IndexPath) -> UITargetedPreview? { bubblePreview(ip) }

    func collectionView(_ cv: UICollectionView, contextMenuConfiguration configuration: UIContextMenuConfiguration,
                        dismissalPreviewForItemAt ip: IndexPath) -> UITargetedPreview? { bubblePreview(ip) }

    func collectionView(_ cv: UICollectionView, shouldHighlightItemAt ip: IndexPath) -> Bool { true }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: false)
        guard let m = message(at: ip) else { return }
        select(m)
    }

    private func select(_ m: Message) {
        guard let viber else { return }
        // A file that is here opens in Quick Look; Viber downloads the others.
        if m.shape == .file, !m.content.isEmpty, FileViewer.show(m.content, name: m.file, over: viber) { return }
        guard let fy = m.tapPoint else { return }
        UTranscriptSelect(viber, m.section, m.item, m.id, fy)
        settleViber()
    }

    // Taps and menus scroll Viber's hidden list to the message; put it back at its end
    // afterwards if the transcript is there, so Viber's jump-to-bottom button stays away.
    private func settleViber() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.settled, let viber = self.viber, self.stickToEnd || self.isAtEnd else { return }
            UTranscriptViberToEnd(viber)
        }
    }

    // The menu is Viber's configuration: Viber's list delegate hears when it shows and goes.
    func collectionView(_ cv: UICollectionView, willDisplayContextMenu configuration: UIContextMenuConfiguration,
                        animator: UIContextMenuInteractionAnimating?) {
        if let viber { UTranscriptMenuEvent(viber, configuration, animator, true) }
    }

    func collectionView(_ cv: UICollectionView, willEndContextMenuInteraction configuration: UIContextMenuConfiguration,
                        animator: UIContextMenuInteractionAnimating?) {
        if let viber { UTranscriptMenuEvent(viber, configuration, animator, false) }
        settleViber()
    }

    // For -unslop.devscript (conv:...): reports without message contents or names.
    @objc func unslopDev(_ cmd: String) -> String {
        let all = order.compactMap { messages[$0] }
        switch cmd {
        case "scroll=top":
            stickToEnd = false
            settled = true
            collection.setContentOffset(CGPoint(x: 0, y: -collection.adjustedContentInset.top), animated: false)
            if let viber { UTranscriptLoadOlder(viber) }
            return "scrolled to top"
        case "openfile":   // the last file, as a tap on its row (Transcript.m asks in My Notes only)
            guard let m = order.reversed().compactMap({ messages[$0] }).first(where: { $0.shape == .file }) else { return "no file" }
            select(m)
            return "file state=\(m.attachment) here=\(!m.content.isEmpty) progress=\(m.progress) shown=\(viber?.presentedViewController is QLPreviewController)"
        case "settle":   // after a dev tap, as after a real one
            settleViber()
            return "settling"
        case "viberpos":   // where Viber's list stands vs the transcript's top row
            let pos = viber.flatMap { UTranscriptViberPosition($0) as? [String: Any] }
            let top = collection.indexPathsForVisibleItems.sorted().first(where: { ip in
                (collection.layoutAttributesForItem(at: ip)?.frame.maxY ?? 0) > collection.contentOffset.y + collection.adjustedContentInset.top
            }).flatMap { message(at: $0) }
            return "viberpos viber atEnd=\((pos?["atEnd"] as? NSNumber)?.boolValue ?? false) top=\(pos?["section"] ?? "-")/\(pos?["item"] ?? "-") card top=\(top.map { "\($0.section)/\($0.item)" } ?? "-") atEnd=\(isAtEnd) settled=\(settled)"
        case "scroll=end":
            stickToEnd = true
            settled = true
            scrollToEnd(animated: false)
            return "scrolled to end"
        case "count":
            let first = all.first?.date.map { ISO8601DateFormatter().string(from: $0) } ?? "-"
            return "count \(all.count) first \(first) atEnd=\(isAtEnd) polling=\(polling)"
        case "last":
            guard let m = all.last else { return "last none" }
            return "last kind=\(m.kind) type=\(m.type) state=\(m.state) status=\(all.compactMap(\.status).last ?? "-") atEnd=\(isAtEnd) inset=\(NSCoder.string(for: collection.adjustedContentInset)) frame=\(NSCoder.string(for: view.frame)) stick=\(stickToEnd) y=\(Int(collection.contentOffset.y)) h=\(Int(collection.contentSize.height)) bh=\(Int(collection.bounds.height)) log=\(syncLog.suffix(6).joined(separator: ","))"
        case let c where c.hasPrefix("text="):   // text=XXXL etc. tries a text size on the transcript alone
            let sizes: [String: UIContentSizeCategory] = ["L": .large, "XXXL": .extraExtraExtraLarge, "AX3": .accessibilityExtraLarge, "AX5": .accessibilityExtraExtraExtraLarge]
            guard let size = sizes[String(c.dropFirst(5))] else { return "sizes: L XXXL AX3 AX5" }
            if #available(iOS 17, *) { traitOverrides.preferredContentSizeCategory = size } else { return "needs iOS 17" }
            return "text \(size.rawValue)"
        case "dismiss":
            viber?.view.endEditing(true)
            return "dismissed"
        case "reactions":
            let r = all.filter { $0.reactionCount > 0 }
            return "reactions \(r.count): " + r.map { "\($0.reactions.joined())x\($0.reactionCount)\($0.reactionMine ? "(mine)" : "")" }.joined(separator: " ")
        case "replies":
            let r = all.filter { !$0.replyUID.isEmpty }
            return "replies \(r.count): " + r.map { "\($0.replyName == "You" ? "you" : "other")/\($0.replyText.isEmpty ? "notext" : "text")/\(byUIDLoaded($0.replyUID) ? "loaded" : "unloaded")/\($0.replyPreview.isEmpty ? "nopic" : "pic")" }.joined(separator: " ")
        case "links":
            let r = all.filter { !$0.linkTitle.isEmpty }
            return "links \(r.count): " + r.map { "title\($0.linkDomain.isEmpty ? "" : "+domain")\($0.linkThumb.isEmpty ? "" : Pictures.image($0.linkThumb) != nil ? "+thumb" : "+thumb(pending)")\($0.linkOnly ? " only" : "")" }.joined(separator: " ")
        case "polls":
            let r = all.filter { !$0.poll.isEmpty }
            return "polls \(r.count): " + r.map { "\($0.poll.count) options \($0.pollVotes) votes" }.joined(separator: " ")
        default:
            return "unknown \(cmd)"
        }
    }

    private func byUIDLoaded(_ uid: String) -> Bool { messages[uid] != nil }
}

// For Transcript.m: where a tap on a row of UTranscriptRows goes (Message.tapPoint), or -1.
@_cdecl("UTranscriptTapPoint")
public func UTranscriptTapPoint(_ row: NSDictionary) -> CGFloat {
    (row as? [String: Any]).flatMap { Message(row: $0).tapPoint } ?? -1
}

@_cdecl("UTranscriptCard")
public func UTranscriptCard(_ viber: UIViewController) -> UIViewController {
    let card = TranscriptCard()
    card.viber = viber
    return card
}

// Parts of one VoiceOver label: line breaks and edge spaces in Viber's texts would make
// VoiceOver pause twice, and empty parts add a pause of their own.
func spokenList(_ parts: [String?]) -> String {
    parts.compactMap { $0?.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))) }
        .filter { !$0.isEmpty }.joined(separator: ", ")
}
