// SPDX-License-Identifier: GPL-3.0-or-later
// Native settings pages: Viber's Settings screen and its pages drawn as the Settings app
// (SettingsPages.m reads them). Stock inset grouped list rows with system switches, values
// and disclosure indicators, section headers, descriptions as footers and one
// capitalization style for row titles.
import UIKit

private struct PageRow {
    let id: String
    let section: Int
    let row: Int
    let title: String
    let subtitle: String?
    let value: String?
    let icon: UIImage?
    let isOn: Bool?
    let enabled: Bool
}

private struct PageSection {
    let header: String?
    let footer: String?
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

private final class PageCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var rows: [String: PageRow] = [:]
    private var sections: [PageSection] = []
    private var pending = false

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
            c.text = self?.sections.indices.contains(ip.section) == true ? self?.sections[ip.section].footer : nil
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
        let raw = USettingsPageSections(viber) as? [[String: Any]] ?? []
        rows = [:]
        sections = []
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        var lastSingle = false
        for (i, sec) in raw.enumerated() {
            var ids: [String] = []
            for r in sec["rows"] as? [[String: Any]] ?? [] {
                let s = r["section"] as? Int ?? 0, n = r["row"] as? Int ?? 0
                let row = PageRow(id: "\(s).\(n)", section: s, row: n, title: titleCase(r["title"] as? String ?? ""),
                                  subtitle: r["subtitle"] as? String, value: r["value"] as? String, icon: r["icon"] as? UIImage,
                                  isOn: (r["switch"] as? NSNumber)?.boolValue, enabled: (r["enabled"] as? NSNumber)?.boolValue ?? true)
                rows[row.id] = row
                ids.append(row.id)
            }
            // Viber gives most rows a section of their own. Such single rows with nothing
            // between them (no description above, no header) share one group, as in the
            // Settings app. Groups Viber made itself stay apart.
            let header = sec["header"] as? String, footer = sec["footer"] as? String
            let single = ids.count == 1
            defer { lastSingle = single }
            if i > 0, single, lastSingle, header == nil, let last = sections.last, last.footer == nil {
                sections[sections.count - 1] = PageSection(header: last.header, footer: footer, rows: last.rows + ids)
            } else {
                sections.append(PageSection(header: header, footer: footer, rows: ids))
            }
        }
        for (i, sec) in sections.enumerated() {
            snap.appendSections([i])
            snap.appendItems(sec.rows, toSection: i)
        }
        snap.reconfigureItems(snap.itemIdentifiers)
        source.apply(snap, animatingDifferences: false)
        collection.collectionViewLayout.invalidateLayout()
    }

    private func configure(_ cell: UICollectionViewListCell, _ id: String) {
        guard let it = rows[id] else { return }
        var c: UIListContentConfiguration = it.subtitle == nil ? .cell() : .subtitleCell()
        c.text = it.title
        c.secondaryText = it.subtitle
        c.secondaryTextProperties.color = .secondaryLabel
        c.image = it.icon
        if it.icon != nil {
            c.imageProperties.maximumSize = CGSize(width: 29, height: 29)
            c.imageProperties.reservedLayoutSize = CGSize(width: 29, height: 29)
        }
        c.textProperties.color = it.enabled ? .label : .secondaryLabel
        cell.contentConfiguration = c
        if let on = it.isOn {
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

    func collectionView(_ cv: UICollectionView, shouldHighlightItemAt ip: IndexPath) -> Bool {
        guard let id = source.itemIdentifier(for: ip), let it = rows[id] else { return false }
        return it.isOn == nil
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let viber, let id = source.itemIdentifier(for: ip), let it = rows[id], it.isOn == nil else { return }
        USettingsPageSelect(viber, it.section, it.row)
    }
}

@_cdecl("USettingsPageCard")
public func USettingsPageCard(_ viber: UIViewController) -> UIViewController {
    let card = PageCard()
    card.viber = viber
    return card
}
