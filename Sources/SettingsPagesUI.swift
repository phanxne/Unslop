// SPDX-License-Identifier: GPL-3.0-or-later
// Native Settings Pages: Viber's Settings screen and its pages drawn as the Settings app
// (SettingsPages.m reads them). Stock inset grouped list rows with system switches, values
// and disclosure indicators, checkmark rows for options, section headers, descriptions as
// footers (their links tappable) and one capitalization style for row titles.
import UIKit

private struct PageRow {
    let id: String
    let section: Int
    let row: Int
    let title: String
    let subtitle: String?
    let value: String?
    let icon: UIImage?
    let round: Bool
    let isOn: Bool?
    let check: Bool?
    let button: Int?
    let action: String?
    let enabled: Bool
}

private struct PageSection {
    let header: String?
    let footer: String?
    let footerLink: String?
    let viberSection: Int?
    let rows: [String]
}

// Row titles in title-style capitalization, as in Apple's Settings ("Show Comment
// Notifications"): Viber mixes it with sentence case. Words already capitalized, numbers
// and words with inner capitals (iPhone, PIN) are left alone.
private let minorWords: Set<String> = ["a", "an", "and", "as", "at", "but", "by", "for", "from", "in", "into", "nor",
                                       "of", "on", "or", "per", "the", "to", "via", "vs", "with"]

private func titleCase(_ s: String) -> String {
    let words = s.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    return words.enumerated().map { i, w in
        guard let first = w.first, first.isLowercase else { return w }
        if w.dropFirst().contains(where: { $0.isUppercase }) { return w }
        let bare = w.lowercased().trimmingCharacters(in: .punctuationCharacters)
        if i > 0 && i < words.count - 1 && minorWords.contains(bare) { return w }
        return first.uppercased() + w.dropFirst()
    }.joined(separator: " ")
}

/// Title-style capitalization for ObjC callers: `NSString *UTitleCase(NSString *s);`
@_cdecl("UTitleCase")
func UTitleCase(_ s: NSString?) -> NSString? {
    guard let s else { return nil }
    return titleCase(s as String) as NSString
}

/// The accent as link text: the shared text-safe accent (4.5:1 on grouped backgrounds), read
/// each time so a changed accent shows at once.
private var accentLinkColor: UIColor { UAccentTextColor() }

private final class PageCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var rows: [String: PageRow] = [:]
    private var sections: [PageSection] = []
    private var pending = false
    private var loading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        let layout = UICollectionViewCompositionalLayout { [weak self] index, env in
            var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            let sec = (self?.sections.indices.contains(index) ?? false) ? self?.sections[index] : nil
            config.headerMode = sec?.header != nil ? .supplementary : .none
            config.footerMode = sec?.footer != nil ? .supplementary : .none
            return NSCollectionLayoutSection.list(using: config, layoutEnvironment: env)
        }
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.backgroundColor = .systemGroupedBackground
        collection.delegate = self
        view.addSubview(collection)
        view.backgroundColor = .systemGroupedBackground

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            self?.configure(cell, id)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) {
            [weak self] view, _, ip in
            var c = UIListContentConfiguration.groupedHeader()
            c.text = self?.sections.indices.contains(ip.section) == true ? self?.sections[ip.section].header : nil
            view.contentConfiguration = c
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionFooter) {
            [weak self] view, _, ip in
            var c = UIListContentConfiguration.groupedFooter()
            let sec = self?.sections.indices.contains(ip.section) == true ? self?.sections[ip.section] : nil
            view.gestureRecognizers?.forEach { view.removeGestureRecognizer($0) }
            view.accessibilityTraits = .staticText
            if let sec, let text = sec.footer, let link = sec.footerLink, let vs = sec.viberSection {
                // The link in the description is tappable and in the tint color, as in Settings.
                let a = NSMutableAttributedString(string: text, attributes: [.foregroundColor: UIColor.secondaryLabel])
                a.addAttribute(.foregroundColor, value: accentLinkColor, range: (text as NSString).range(of: link, options: .backwards))
                c.attributedText = a
                view.isUserInteractionEnabled = true
                view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(PageCard.footerTapped(_:))))
                view.tag = vs
                view.accessibilityTraits = .link
                view.accessibilityHint = link
            } else {
                c.text = sec?.footer
            }
            view.contentConfiguration = c
        }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { cv, ip, id in
            cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: id)
        }
        source.supplementaryViewProvider = { cv, kind, ip in
            kind == UICollectionView.elementKindSectionHeader
                ? cv.dequeueConfiguredReusableSupplementary(using: header, for: ip)
                : cv.dequeueConfiguredReusableSupplementary(using: footer, for: ip)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: .UChatInfoChanged, object: nil)
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
        // Viber fills some values in after the page appears (Storage's sizes).
        for t in [0.6, 1.5, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.reload() }
        }
    }

    @objc private func changed(_ n: Notification) {
        guard (n.object as AnyObject?) === viber, !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pending = false
            self?.reload()
        }
    }

    // Called by SettingsPages.m after Viber appears or lays out.
    @objc func unslopSync() {
        guard let viber else { return }
        if viber.contentScrollView(for: .top) !== collection { viber.setContentScrollView(collection, for: [.top, .bottom]) }
    }

    private func reload() {
        guard let viber else { return }
        let extra = USettingsPageExtra(viber) as? [[String: Any]] ?? []
        let raw = extra + (USettingsPageSections(viber) as? [[String: Any]] ?? [])
        rows = [:]
        sections = []
        loading = false
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        var lastSingle = false
        for (i, sec) in raw.enumerated() {
            if (sec["loading"] as? NSNumber)?.boolValue == true { loading = true }
            var ids: [String] = []
            for (k, r) in (sec["rows"] as? [[String: Any]] ?? []).enumerated() {
                let s = r["section"] as? Int ?? -1, n = r["row"] as? Int ?? k
                let button = (r["button"] as? NSNumber)?.intValue
                let round = (r["round"] as? NSNumber)?.boolValue ?? false
                let title = r["title"] as? String ?? ""
                let id = s < 0 ? "x\(i).\(k)" : button.map { "\(s).\(n).\($0)" } ?? "\(s).\(n)"
                // Names of people and chats keep their own spelling.
                let row = PageRow(id: id, section: s, row: n, title: round ? title : titleCase(title),
                                  subtitle: r["subtitle"] as? String, value: r["value"] as? String, icon: r["icon"] as? UIImage, round: round,
                                  isOn: (r["switch"] as? NSNumber)?.boolValue, check: (r["check"] as? NSNumber)?.boolValue, button: button,
                                  action: r["action"] as? String, enabled: (r["enabled"] as? NSNumber)?.boolValue ?? true)
                rows[row.id] = row
                ids.append(row.id)
            }
            // Viber gives most rows a section of their own. Such single rows with nothing
            // between them (no description above, no header) share one group, as in the
            // Settings app. Groups Viber made itself stay apart.
            let header = sec["header"] as? String, footer = sec["footer"] as? String
            let link = sec["footerLink"] as? String, vs = (sec["section"] as? NSNumber)?.intValue
            let single = ids.count == 1 && rows[ids[0]]?.check == nil && rows[ids[0]]?.action == nil
            defer { lastSingle = single }
            if i > 0, single, lastSingle, header == nil, let last = sections.last, last.footer == nil {
                sections[sections.count - 1] = PageSection(header: last.header, footer: footer, footerLink: link, viberSection: vs, rows: last.rows + ids)
            } else {
                sections.append(PageSection(header: header, footer: footer, footerLink: link, viberSection: vs, rows: ids))
            }
        }
        for (i, sec) in sections.enumerated() {
            snap.appendSections([i])
            snap.appendItems(sec.rows, toSection: i)
        }
        snap.reconfigureItems(snap.itemIdentifiers)
        source.apply(snap, animatingDifferences: false)
        collection.collectionViewLayout.invalidateLayout()
        if loading {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.reload() }
        }
    }

    private func configure(_ cell: UICollectionViewListCell, _ id: String) {
        guard let it = rows[id] else { return }
        var c: UIListContentConfiguration = it.subtitle == nil ? .cell() : .subtitleCell()
        c.text = it.title
        c.secondaryText = it.subtitle
        c.secondaryTextProperties.color = .secondaryLabel
        c.image = it.icon
        if it.icon != nil {
            let side: CGFloat = it.round ? 36 : 29
            c.imageProperties.maximumSize = CGSize(width: side, height: side)
            c.imageProperties.reservedLayoutSize = CGSize(width: side, height: side)
            if it.round { c.imageProperties.cornerRadius = side / 2 }
        }
        c.textProperties.color = it.enabled ? .label : .secondaryLabel
        if it.action != nil { c.textProperties.color = it.enabled ? .tintColor : .secondaryLabel }
        cell.contentConfiguration = c
        cell.accessibilityTraits.remove(.selected)
        if let checked = it.check {
            cell.accessories = checked ? [.checkmark()] : []
            if checked { cell.accessibilityTraits.insert(.selected) }
        } else if it.section < 0 && it.action == nil {
            // Information only (Storage's sizes).
            cell.accessories = it.value.map { [.label(text: $0, options: .init(tintColor: .secondaryLabel))] } ?? []
        } else if it.action != nil {
            cell.accessories = it.value.map { [.label(text: $0, options: .init(tintColor: .secondaryLabel))] } ?? []
        } else if let on = it.isOn {
            let sw = UISwitch()
            sw.isOn = on
            sw.isEnabled = it.enabled
            sw.accessibilityLabel = it.title
            sw.addAction(UIAction { [weak self, weak sw] _ in
                guard let self, let viber = self.viber, let sw else { return }
                USettingsPageToggle(viber, it.section, it.row, sw.isOn)
                // Viber may refuse or ask first: show what it kept.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.reload() }
            }, for: .valueChanged)
            cell.accessories = [.customView(configuration: .init(customView: sw, placement: .trailing()))]
            cell.accessibilityTraits.remove(.button)
        } else if let v = it.value {
            cell.accessories = [.label(text: v, options: .init(tintColor: .secondaryLabel)), .disclosureIndicator()]
        } else {
            cell.accessories = [.disclosureIndicator()]
        }
    }

    @objc private func footerTapped(_ g: UITapGestureRecognizer) {
        guard let viber, let v = g.view else { return }
        USettingsPageFooterLink(viber, v.tag)
    }

    func collectionView(_ cv: UICollectionView, shouldHighlightItemAt ip: IndexPath) -> Bool {
        guard let id = source.itemIdentifier(for: ip), let it = rows[id] else { return false }
        return it.isOn == nil && (it.section >= 0 || it.action != nil)
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let viber, let id = source.itemIdentifier(for: ip), let it = rows[id], it.isOn == nil, it.enabled else { return }
        if let action = it.action { USettingsPageAction(viber, action) }
        else if let b = it.button { USettingsPageChoose(viber, it.section, it.row, b) }
        else { USettingsPageSelect(viber, it.section, it.row) }
        if it.action != nil || it.button != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.reload() }
        }
    }
}

@_cdecl("USettingsPageCard")
public func USettingsPageCard(_ viber: UIViewController) -> UIViewController {
    let card = PageCard()
    card.viber = viber
    return card
}
