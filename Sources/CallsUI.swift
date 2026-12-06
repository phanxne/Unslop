// SPDX-License-Identifier: GPL-3.0-or-later
// Native calls: the Calls tab drawn as the Phone app's recents, from Viber's own rows
// (Calls.m). One plain list with a filter menu, the keypad and contacts as bar buttons, and
// rows that open the call's details. No row has a call button.
import SwiftUI
import UIKit

private struct Call {
    let id: String
    let section: Int
    let row: Int
    let name: String
    let type: String
    let date: String
    let missed: Bool
    let outgoing: Bool
    let video: Bool
    let viberOut: Bool
    let avatar: UIImage?

    func with(avatar a: UIImage?) -> Call {
        Call(id: id, section: section, row: row, name: name, type: type, date: date, missed: missed,
             outgoing: outgoing, video: video, viberOut: viberOut, avatar: a)
    }
}

private enum Filter: CaseIterable {
    case all, missed, viber, viberOut

    var title: String {
        switch self {
        case .all: return "All"
        case .missed: return "Missed"
        case .viber: return "Viber"
        case .viberOut: return "Viber Out"
        }
    }

    var empty: String {
        switch self {
        case .all: return "No Recents"
        case .missed: return "No Missed Calls"
        case .viber: return "No Viber Calls"
        case .viberOut: return "No Viber Out Calls"
        }
    }

    func keeps(_ c: Call) -> Bool {
        switch self {
        case .all: return true
        case .missed: return c.missed
        case .viber: return !c.viberOut
        case .viberOut: return c.viberOut
        }
    }
}

private func isRed(_ hex: String) -> Bool {
    guard hex.count == 6, let v = Int(hex, radix: 16) else { return false }
    let r = (v >> 16) & 0xFF, g = (v >> 8) & 0xFF, b = v & 0xFF
    return r > 180 && g < 110 && b < 110
}

private func calls(from raw: [Any]) -> [Call] {
    var out: [Call] = []
    for case let sec as [String: Any] in raw {
        for case let r as [String: Any] in sec["rows"] as? [Any] ?? [] {
            let texts = r["texts"] as? [[String: Any]] ?? []
            guard let first = texts.first, let name = first["text"] as? String else { continue }
            let icons = (r["icons"] as? [String] ?? []).map { $0.lowercased() }
            var date = "", type: [String] = []
            for t in texts.dropFirst() {
                guard let s = t["text"] as? String else { continue }
                if (t["x"] as? Double ?? 0) > 200 && date.isEmpty { date = s } else { type.append(s) }
            }
            let kind = type.joined(separator: " ")
            let k = kind.lowercased()
            let section = r["section"] as? Int ?? 0, row = r["row"] as? Int ?? 0
            out.append(Call(id: "\(section).\(row)", section: section, row: row, name: name, type: kind, date: date,
                            missed: isRed(first["color"] as? String ?? "") || icons.contains { $0.contains("missed") },
                            outgoing: icons.contains { $0.contains("outgoing") },
                            video: k.contains("video") || icons.contains { $0.contains("video") },
                            viberOut: k.contains("viber out") || icons.contains { $0.contains("viberout") },
                            avatar: (r["pictures"] as? [UIImage])?.first { $0.size.width > 1 }))
        }
    }
    return out
}

private final class CallsCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var all: [Call] = []
    private var byID: [String: Call] = [:]
    private var filter = Filter.all
    private var avatars: [String: UIImage] = [:]
    private var retries = 0
    private var pending = false
    private var showing: Bool?
    private var savedLeft: [UIBarButtonItem]?
    private var savedRight: [UIBarButtonItem]?

    private lazy var filterItem: UIBarButtonItem = {
        let b = UIBarButtonItem(title: "Filter", image: UIImage(systemName: "line.3.horizontal.decrease"), menu: filterMenu())
        b.accessibilityLabel = "Filter"
        return b
    }()

    private lazy var keypadItem: UIBarButtonItem = {
        let b = UIBarButtonItem(title: "Keypad", image: UIImage(systemName: "circle.grid.3x3.fill"), primaryAction: UIAction { [weak self] _ in
            if let v = self?.viber { UCallsKeypad(v) }
        })
        b.accessibilityLabel = "Keypad"
        return b
    }()

    private lazy var contactsItem: UIBarButtonItem = {
        let b = UIBarButtonItem(title: "Contacts", image: UIImage(systemName: "person.crop.circle"), primaryAction: UIAction { [weak self] _ in
            if let v = self?.viber { UCallsShowContacts(v) }
        })
        b.accessibilityLabel = "Contacts"
        return b
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        var cfg = UICollectionLayoutListConfiguration(appearance: .plain)
        cfg.backgroundColor = .systemBackground
        cfg.itemSeparatorHandler = { ip, c in
            var c = c
            if ip.item == 0 { c.topSeparatorVisibility = .hidden }
            return c
        }
        cfg.trailingSwipeActionsConfigurationProvider = { [weak self] ip in self?.swipe(ip) }
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: cfg))
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.delegate = self
        view.addSubview(collection)
        view.backgroundColor = .systemBackground

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            self?.configure(cell, id)
        }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { cv, ip, id in
            cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: id)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pending = false
            self?.reload()
        }
    }

    // Called by Calls.m after Viber lays out or switches lists: the card shows only over
    // Viber's Recent list, and the bar carries the Phone app's buttons while it does.
    @objc func unslopSync() {
        guard let viber else { return }
        let now = UCallsShowingRecents(viber)
        let item = viber.navigationItem
        if now {
            if item.leftBarButtonItems?.first !== filterItem { savedLeft = item.leftBarButtonItems; item.leftBarButtonItems = [filterItem] }
            if item.rightBarButtonItems?.first !== keypadItem { savedRight = item.rightBarButtonItems; item.rightBarButtonItems = [keypadItem, contactsItem] }
        } else {
            if item.leftBarButtonItems?.first === filterItem { item.leftBarButtonItems = savedLeft }
            if item.rightBarButtonItems?.first === keypadItem { item.rightBarButtonItems = savedRight }
        }
        guard showing != now else { return }
        showing = now
        view.isHidden = !now
        viber.setContentScrollView(now ? collection : nil, for: [.top, .bottom])
        if now { retries = 0; reload() }
    }

    @objc func unslopFilter(_ title: String) {
        guard let f = Filter.allCases.first(where: { $0.title == title }) else { return }
        choose(f)
    }

    private func choose(_ f: Filter) {
        filter = f
        filterItem.menu = filterMenu()
        filterItem.image = UIImage(systemName: f == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
        filterItem.accessibilityValue = f == .all ? nil : f.title
        apply()
    }

    private func filterMenu() -> UIMenu {
        UIMenu(options: .singleSelection, children: Filter.allCases.map { f in
            UIAction(title: f.title, state: f == filter ? .on : .off) { [weak self] _ in self?.choose(f) }
        })
    }

    private func reload() {
        guard let viber, let recents = UCallsRecentsController(viber) else { return }
        all = calls(from: UChatInfoSections(recents) ?? []).map { c in
            // Viber's own avatar view for rows it has on screen; else the last one seen.
            if let a = UCallsAvatar(viber, c.section, c.row) { avatars[c.name] = a }
            return c.with(avatar: avatars[c.name])
        }
        // Viber fills its list a moment after it shows: look again until it has.
        if all.isEmpty && retries < 6 {
            retries += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.reload() }
        } else if !all.isEmpty {
            retries = 0
        }
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        apply()
    }

    private func apply() {
        let shown = all.filter { filter.keeps($0) }
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        snap.appendSections([0])
        snap.appendItems(shown.map(\.id), toSection: 0)
        snap.reconfigureItems(snap.itemIdentifiers)
        source.apply(snap, animatingDifferences: false)
        if #available(iOS 17, *) {
            if shown.isEmpty {
                var c = UIContentUnavailableConfiguration.empty()
                c.text = filter.empty
                contentUnavailableConfiguration = c
            } else {
                contentUnavailableConfiguration = nil
            }
        }
    }

    private func configure(_ cell: UICollectionViewListCell, _ id: String) {
        guard let call = byID[id] else { return }
        var c = UIListContentConfiguration.subtitleCell()
        c.text = call.name
        c.textProperties.font = .preferredFont(forTextStyle: .headline)
        c.textProperties.color = call.missed ? .systemRed : .label
        let glyph = call.video ? "video.fill" : (call.outgoing ? "phone.arrow.up.right.fill" : "phone.fill")
        let line = NSMutableAttributedString()
        if let img = UIImage(systemName: glyph, withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption1))?
            .withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal) {
            line.append(NSAttributedString(attachment: NSTextAttachment(image: img)))
            line.append(NSAttributedString(string: " "))
        }
        // At accessibility text sizes the date moves under the type, leaving the name the width.
        let big = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        line.append(NSAttributedString(string: big && !call.date.isEmpty ? "\(call.type)\n\(call.date)" : call.type))
        line.addAttributes([.font: UIFont.preferredFont(forTextStyle: .subheadline), .foregroundColor: UIColor.secondaryLabel],
                           range: NSRange(location: 0, length: line.length))
        c.secondaryAttributedText = line
        c.textToSecondaryTextVerticalPadding = 2
        c.image = call.avatar ?? UIImage(systemName: "person.crop.circle.fill")
        c.imageProperties.tintColor = .systemGray3
        c.imageProperties.maximumSize = CGSize(width: 40, height: 40)
        c.imageProperties.reservedLayoutSize = CGSize(width: 40, height: 40)
        c.imageProperties.cornerRadius = 20
        cell.contentConfiguration = c
        let info = UICellAccessory.detail(displayed: .always, actionHandler: { [weak self] in self?.open(call) })
        cell.accessories = big ? [info] : [
            .label(text: call.date, options: .init(tintColor: .secondaryLabel, font: .preferredFont(forTextStyle: .subheadline))),
            info,
        ]
        cell.accessibilityLabel = [call.name, call.missed ? "Missed" : nil, call.type, call.date].compactMap { $0 }.joined(separator: ", ")
        cell.accessibilityHint = "Shows call details"
    }

    private func open(_ call: Call) {
        guard let viber else { return }
        UCallsOpen(viber, call.section, call.row)
    }

    private func swipe(_ ip: IndexPath) -> UISwipeActionsConfiguration? {
        guard let viber, let id = source.itemIdentifier(for: ip), let call = byID[id],
              UCallsCanDelete(viber, call.section, call.row) else { return nil }
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            if let v = self?.viber { UCallsDelete(v, call.section, call.row) }
            done(true)
        }
        delete.image = UIImage(systemName: "trash.fill")
        return UISwipeActionsConfiguration(actions: [delete])
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let id = source.itemIdentifier(for: ip), let call = byID[id] else { return }
        open(call)
    }
}

@_cdecl("UCallsCard")
public func UCallsCard(_ viber: UIViewController) -> UIViewController {
    let card = CallsCard()
    card.viber = viber
    return card
}
