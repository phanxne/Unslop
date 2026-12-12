// SPDX-License-Identifier: GPL-3.0-or-later
// Native Chat Info: Viber's chat info screen as a Contacts card.
//
// A stock inset grouped list (UICollectionView list with system cells, disclosure
// indicators and switches) under a SwiftUI card with the picture, the name and labeled
// action buttons. The rows are Viber's own, read through ChatInfo.m; every tap is handed back
// to Viber's controller, so Viber does the work.

import SwiftUI
import UIKit

// MARK: - rows

private enum Kind: Hashable {
    case card
    case media          // thumbnails of shared media
    case toggle         // a switch
    case link           // opens another screen: disclosure indicator
    case action         // does something here: tinted text, red when destructive
    case info           // a value to read and copy (phone number)
    case person         // a member with a picture
}

private struct Row {
    let id: String
    var kind: Kind
    let section: Int
    let row: Int
    var title = ""
    var value: String?
    var on = false
    var destructive = false
    var pictures: [UIImage] = []
}

private struct InfoGroup {
    var rows: [Row]
    var footer: String?
}

private func isRed(_ hex: String) -> Bool {
    guard hex.count == 6, let v = Int(hex, radix: 16) else { return false }
    return (v >> 16) & 0xff > 180 && (v >> 8) & 0xff < 110 && v & 0xff < 110
}

/// Viber mixes "Hide This Chat" and "Block this Contact": titles get one style, Apple's
/// title case. Words of the contact's name are left as they are.
private func titleCase(_ s: String, keeping name: String) -> String {
    let small: Set<String> = ["a", "an", "the", "and", "or", "to", "in", "of", "for", "on", "with", "at", "by", "from"]
    let nameWords = Set(name.split(separator: " ").map(String.init))
    var out: [String] = []
    for (i, w) in s.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
        let word = String(w)
        if nameWords.contains(word) || word.isEmpty || word.first?.isLowercase != true || (i > 0 && small.contains(word)) {
            out.append(word)
        } else {
            out.append(word.prefix(1).uppercased() + word.dropFirst())
        }
    }
    return out.joined(separator: " ")
}

private struct Parsed {
    var groups: [InfoGroup] = []
    var encryption: String?
    var search: (Int, Int)?
    var mediaHeader: (Int, Int)?
}

private func parse(_ raw: [Any], name: String) -> Parsed {
    var p = Parsed()
    for case let sec as [String: Any] in raw {
        var rows: [Row] = []
        for case let r as [String: Any] in sec["rows"] as? [Any] ?? [] {
            let cls = r["class"] as? String ?? ""
            let s = r["section"] as? Int ?? 0, n = r["row"] as? Int ?? 0
            let texts = (r["texts"] as? [[String: Any]] ?? []).filter { $0["button"] == nil }
            let icons = r["icons"] as? [String] ?? []
            let pictures = r["pictures"] as? [UIImage] ?? []
            let first = texts.first?["text"] as? String ?? ""
            let second = texts.count > 1 ? texts[1]["text"] as? String : nil
            let id = "\(s).\(n).\(cls)"
            if cls.contains("EncryptionCell") { p.encryption = first; continue }
            if icons.contains("search_in_chat_option_icon") { p.search = (s, n); continue }
            if cls.contains("MediaGalleryHeaderCell") { p.mediaHeader = (s, n) }
            if cls.contains("MediaGalleryCell") && !cls.contains("Header") {
                if !pictures.isEmpty { rows.append(Row(id: id, kind: .media, section: s, row: n, pictures: pictures)) }
                continue
            }
            if first.isEmpty && pictures.isEmpty { continue }   // spacers
            var row = Row(id: id, kind: .action, section: s, row: n, title: titleCase(first, keeping: name), value: second)
            if let on = r["switch"] as? Bool {
                row = Row(id: id, kind: .toggle, section: s, row: n, title: titleCase(first, keeping: name), on: on)
            } else if icons.contains("chatInfoPhoneNumberIcon") {
                row = Row(id: id, kind: .info, section: s, row: n, title: first, value: second)
            } else if !pictures.isEmpty && !cls.contains("Media") {
                row.kind = .person
                row.title = first
                row.pictures = pictures
            } else if icons.contains("chatInfoRightChevron") || cls.contains("TitleValueCell") || cls.contains("MediaGalleryHeaderCell")
                        || first.localizedCaseInsensitiveContains("disappearing") {
                row.kind = .link
            } else {
                row.destructive = texts.first.map { isRed($0["color"] as? String ?? "") } ?? false
                row.value = nil
            }
            rows.append(row)
        }
        if !rows.isEmpty { p.groups.append(InfoGroup(rows: rows)) }
    }
    return p
}

// MARK: - the card at the top

private struct CardButton: Identifiable {
    let id: String
    let title: String
    let symbol: String
}

private struct CardHeader: View {
    let name: String
    let status: String?
    let avatar: UIImage?
    let buttons: [CardButton]
    let tap: (String) -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(spacing: 12) {
            Button { tap("avatar") } label: {
                Group {
                    if let avatar {
                        Image(uiImage: avatar).resizable().scaledToFill()
                    } else {
                        Monogram(name: name)
                    }
                }
                .frame(width: 100, height: 100)
                .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name.isEmpty ? "Photo" : "\(name), Photo")

            VStack(spacing: 4) {
                Text(name).font(.title.weight(.semibold)).multilineTextAlignment(.center)
                if let status, !status.isEmpty {
                    Text(status).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if !buttons.isEmpty {
                // One row as in Contacts; two columns at accessibility sizes so labels fit.
                let cols = size.isAccessibilitySize ? min(2, buttons.count) : buttons.count
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: max(cols, 1)), spacing: 8) {
                    ForEach(buttons) { b in
                        Button { tap(b.id) } label: {
                            VStack(spacing: 4) {
                                Image(systemName: b.symbol).font(.title3).accessibilityHidden(true)
                                Text(b.title).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .padding(.vertical, 7)
                            .padding(.horizontal, 8)
                        }
                        .buttonStyle(TileStyle())
                        .accessibilityLabel(b.title)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

private struct InfoToggle: View {
    let title: String
    let changed: (Bool) -> Void
    @State private var on: Bool

    init(title: String, on: Bool, changed: @escaping (Bool) -> Void) {
        self.title = title
        self.changed = changed
        _on = State(initialValue: on)
    }

    var body: some View {
        Toggle(title, isOn: Binding(get: { on }, set: { v in on = v; changed(v) }))
    }
}

// Contacts' buttons under the name: the color of the list's rows, dimmed while pressed.
private struct TileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .background(Color(configuration.isPressed ? .systemGray4 : .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
    }
}

private struct MediaStrip: View {
    let pictures: [UIImage]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(pictures.prefix(4).enumerated()), id: \.offset) { _, img in
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(Image(uiImage: img).resizable().scaledToFill())
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            if pictures.count < 4 {
                ForEach(0..<(4 - pictures.count), id: \.self) { _ in Color.clear.aspectRatio(1, contentMode: .fit) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pictures.isEmpty ? "Shared media" : "Shared media, \(pictures.count) shown")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - the screen

private final class ChatInfoCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var parsed = Parsed()
    private var header: [String: Any] = [:]
    private var rows: [String: Row] = [:]
    private var pending = false

    private var name: String { header["name"] as? String ?? "" }

    override func viewDidLoad() {
        super.viewDidLoad()
        let layoutConfig = UICollectionViewCompositionalLayoutConfiguration()
        layoutConfig.interSectionSpacing = 0
        let layout = UICollectionViewCompositionalLayout(sectionProvider: { [weak self] index, env in
            var cfg = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            let footer = self?.footer(of: index)
            cfg.footerMode = footer == nil ? .none : .supplementary
            if index == 0 {
                cfg.showsSeparators = false
                cfg.backgroundColor = .clear
            }
            return NSCollectionLayoutSection.list(using: cfg, layoutEnvironment: env)
        }, configuration: layoutConfig)
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.backgroundColor = .systemGroupedBackground
        collection.delegate = self
        view.addSubview(collection)
        view.backgroundColor = .systemGroupedBackground

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            self?.configure(cell, id)
        }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { cv, ip, id in
            cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: id)
        }
        let footerReg = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionFooter) { [weak self] v, _, ip in
            var c = UIListContentConfiguration.groupedFooter()
            c.text = self?.footer(of: ip.section)
            v.contentConfiguration = c
        }
        source.supplementaryViewProvider = { cv, kind, ip in
            cv.dequeueConfiguredReusableSupplementary(using: footerReg, for: ip)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: .UChatInfoChanged, object: nil)
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    @objc private func changed(_ n: Notification) {
        guard (n.object as AnyObject?) === viber, !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.pending = false
            self?.reload()
        }
    }

    private func footer(of section: Int) -> String? {
        section == 0 ? parsed.encryption : nil
    }

    private func reload() {
        guard let viber else { return }
        header = UChatInfoHeader(viber) as? [String: Any] ?? [:]
        parsed = parse(UChatInfoSections(viber) as? [Any] ?? [], name: name)
        rows = [:]
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        snap.appendSections([0])
        snap.appendItems(["card"], toSection: 0)
        for (i, g) in parsed.groups.enumerated() {
            snap.appendSections([i + 1])
            for r in g.rows { rows[r.id] = r }
            snap.appendItems(g.rows.map(\.id), toSection: i + 1)
        }
        snap.reconfigureItems(snap.itemIdentifiers)
        source.apply(snap, animatingDifferences: false)
        updateTitle()
    }

    private var buttons: [CardButton] {
        let have = header["actions"] as? [String] ?? []
        var out: [CardButton] = []
        if have.contains("call") { out.append(CardButton(id: "call", title: "Call", symbol: "phone.fill")) }
        if have.contains("video") { out.append(CardButton(id: "video", title: "Video", symbol: "video.fill")) }
        if parsed.search != nil { out.append(CardButton(id: "search", title: "Search", symbol: "magnifyingglass")) }
        if have.contains("add") { out.append(CardButton(id: "add", title: "Add", symbol: "person.crop.circle.badge.plus")) }
        if have.contains("share") { out.append(CardButton(id: "share", title: "Share", symbol: "square.and.arrow.up")) }
        if have.contains("shareBusiness") { out.append(CardButton(id: "shareBusiness", title: "Share", symbol: "square.and.arrow.up")) }
        return out
    }

    private func tapHeader(_ id: String) {
        guard let viber else { return }
        if id == "search", let s = parsed.search { UChatInfoSelect(viber, s.0, s.1); return }
        UChatInfoHeaderAction(viber, id)
    }

    private func configure(_ cell: UICollectionViewListCell, _ id: String) {
        cell.accessories = []
        if id == "card" {
            cell.contentConfiguration = UIHostingConfiguration {
                CardHeader(name: name, status: header["status"] as? String, avatar: header["avatar"] as? UIImage,
                           buttons: buttons, tap: { [weak self] in self?.tapHeader($0) })
            }
            .margins(.horizontal, 0)
            cell.backgroundConfiguration = .clear()
            return
        }
        guard let r = rows[id] else { return }
        cell.backgroundConfiguration = nil
        switch r.kind {
        case .card:
            break
        case .media:
            cell.contentConfiguration = UIHostingConfiguration { MediaStrip(pictures: r.pictures) }
        case .toggle:
            // A SwiftUI toggle: VoiceOver reads the title, "Switch" and On or Off, and a double
            // tap flips it.
            cell.contentConfiguration = UIHostingConfiguration {
                InfoToggle(title: r.title, on: r.on) { [weak self] on in
                    guard let viber = self?.viber else { return }
                    UChatInfoToggle(viber, r.section, r.row, on)
                }
            }
            cell.accessories = []
        case .link:
            var c = UIListContentConfiguration.valueCell()
            c.text = r.title
            c.secondaryText = r.value
            cell.contentConfiguration = c
            cell.accessories = [.disclosureIndicator()]
            cell.accessibilityValue = r.value
        case .action:
            var c = UIListContentConfiguration.cell()
            c.text = r.title
            c.textProperties.color = r.destructive ? .systemRed : UAccentTextColor()
            cell.contentConfiguration = c
            cell.accessibilityTraits.insert(.button)   // VoiceOver: it does something, as a button
        case .info:
            var c = UIListContentConfiguration.subtitleCell()
            c.text = r.title
            c.textProperties.font = .preferredFont(forTextStyle: .subheadline)
            c.textProperties.color = .secondaryLabel
            c.secondaryText = r.value
            c.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
            c.secondaryTextProperties.color = .label
            c.textToSecondaryTextVerticalPadding = 2
            cell.contentConfiguration = c
            cell.accessibilityTraits.remove(.button)   // a reused action cell keeps it otherwise
        case .person:
            var c = UIListContentConfiguration.subtitleCell()
            c.text = r.title
            c.secondaryText = r.value
            c.secondaryTextProperties.color = .secondaryLabel
            c.image = r.pictures.first ?? UMonogramImage(r.title as NSString, 40)
            c.imageProperties.maximumSize = CGSize(width: 40, height: 40)
            c.imageProperties.reservedLayoutSize = CGSize(width: 40, height: 40)
            c.imageProperties.cornerRadius = 20
            cell.contentConfiguration = c
            cell.accessories = [.disclosureIndicator()]
        }
    }

    // MARK: taps

    func collectionView(_ cv: UICollectionView, shouldHighlightItemAt ip: IndexPath) -> Bool {
        guard let id = source.itemIdentifier(for: ip), let r = rows[id] else { return false }
        return r.kind != .toggle && r.kind != .info
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let viber, let id = source.itemIdentifier(for: ip), let r = rows[id] else { return }
        switch r.kind {
        case .media:
            if let m = parsed.mediaHeader { UChatInfoSelect(viber, m.0, m.1) }
        case .link, .action, .person:
            UChatInfoSelect(viber, r.section, r.row)
        default:
            break
        }
    }

    func collectionView(_ cv: UICollectionView, contextMenuConfigurationForItemsAt ips: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let ip = ips.first, let id = source.itemIdentifier(for: ip), let r = rows[id], r.kind == .info, let v = r.value else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in
            UIMenu(children: [UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = v }])
        })
    }

    // The name shows in the bar once the card has scrolled away, as in Contacts.
    func scrollViewDidScroll(_ sv: UIScrollView) { updateTitle() }

    private func updateTitle() {
        guard let viber else { return }
        let past = collection.contentOffset.y + collection.adjustedContentInset.top > 150
        UChatInfoHideViber(viber, view)
        let want: String? = past ? name : nil
        if viber.navigationItem.titleView != nil && past { viber.navigationItem.titleView = nil }
        if viber.navigationItem.title != want { viber.navigationItem.title = want }
        // Viber's info and edit buttons are read out as their images' names, in lowercase.
        let spoken = ["info": "Info", "edit": "Edit"]
        for item in viber.navigationItem.rightBarButtonItems ?? [] {
            let shown = item.customView ?? (item.responds(to: NSSelectorFromString("view")) ? item.value(forKey: "view") as? UIView : nil)
            if let label = item.accessibilityLabel ?? shown?.accessibilityLabel, let want = spoken[label] {
                item.accessibilityLabel = want
                shown?.accessibilityLabel = want
            }
        }
    }
}

// MARK: - entry point for Objective-C

@_cdecl("UChatInfoCard")
public func UChatInfoCard(_ viber: UIViewController) -> UIViewController {
    let card = ChatInfoCard()
    card.viber = viber
    return card
}
