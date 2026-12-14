// SPDX-License-Identifier: GPL-3.0-or-later
// Native Search: Viber's chat search results drawn as Messages search results, from Viber's
// own result rows (Search.m). Viber's pages (Chats, Messages) become a segmented control, its
// sections a stock plain list with headers, and its rows lose their call buttons: a tap opens
// the chat or message through Viber's row. No results and loading are the system's views.
import SwiftUI
import UIKit

private struct Hit {
    let id: String
    let section: Int
    let row: Int
    let name: String
    let detail: String
    let marks: [NSRange]
    let verified: Bool
    let button: Bool   // Viber's "View more" row
    var avatar: UIImage?
    var key: String { name + "|" + detail }
}

// A section header is read as a heading, and its button on its own. The heading is an element of
// its own here: the list adds Button to any of the header's views.
private final class HeadingElement: UIAccessibilityElement {
    weak var view: UIView?
    override var accessibilityFrame: CGRect {
        get { view.map { UIAccessibility.convertToScreenCoordinates($0.bounds, in: $0) } ?? .zero }
        set {}
    }
}

@MainActor private func headingAccessibility(_ cell: UICollectionViewListCell, _ title: String?, _ button: UIButton?) {
    guard let button else {
        cell.accessibilityElements = nil
        cell.isAccessibilityElement = true   // a reused header may have had its button
        cell.accessibilityLabel = title
        cell.accessibilityTraits = .header
        return
    }
    let heading = HeadingElement(accessibilityContainer: cell)
    heading.view = cell.contentView
    heading.accessibilityLabel = title
    heading.accessibilityTraits = .header
    cell.isAccessibilityElement = false
    cell.accessibilityElements = [heading, button]
}

private struct HitRow: View {
    let hit: Hit
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .body) private var scaledSide: CGFloat = 40
    private var avatarSide: CGFloat { min(scaledSide, 60) }

    var body: some View {
        if hit.button { more } else { row }
    }

    // Shows more of the section, as an accent text row lined up with the names.
    private var more: some View {
        Text(hit.name.capitalized(with: .current))
            .font(.body)
            .foregroundStyle(Color(uiColor: UAccentTextColor()))
            .padding(.leading, avatarSide + 12)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .alignmentGuide(.listRowSeparatorLeading) { _ in avatarSide + 12 }
            .accessibilityAddTraits(.isButton)
    }

    private var row: some View {
        HStack(alignment: .center, spacing: 12) {
            avatar
                .frame(width: avatarSide, height: avatarSide)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // The mark flows with the name, so a long name wraps between words.
                Text(hit.verified ? "\(hit.name) \(Text(Image(systemName: "checkmark.seal.fill")).font(.caption).foregroundColor(.secondary))" : "\(hit.name)")
                    .font(.headline)
                    .lineLimit(size.isAccessibilitySize ? 3 : 1)
                if !hit.detail.isEmpty {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(size.isAccessibilitySize ? 4 : 2)
                }
            }
            .alignmentGuide(.listRowSeparatorLeading) { d in d[.leading] }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenList([hit.name, hit.verified ? "Verified" : nil, hit.detail]))
        .accessibilityAddTraits(.isButton)
    }

    // The part Viber matched, in the primary color and bold, as Messages shows it.
    private var detail: AttributedString {
        var a = AttributedString(hit.detail)
        for r in hit.marks {
            guard let range = Range(r, in: a) else { continue }
            a[range].foregroundColor = .primary
            a[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return a
    }

    @ViewBuilder private var avatar: some View {
        if let a = hit.avatar {
            Image(uiImage: a).resizable().scaledToFill()
        } else {
            Monogram(name: hit.name)
        }
    }
}

@available(iOS 17.0, *)
private final class SearchCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var scopes: UISegmentedControl!
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var hits: [String: Hit] = [:]
    private var titles: [Int: String] = [:]    // section header per Viber section
    private var more: [Int: String] = [:]      // its "show all" button's title
    private var avatars: [String: UIImage] = [:]
    private var signature = ""
    private var timer: Timer?
    private var pending = false
    private var overlap: CGFloat = 0
    private var unavailableBottom: NSLayoutConstraint?
    private var unavailableBox: UIView?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        scopes = UISegmentedControl(items: [])
        scopes.translatesAutoresizingMaskIntoConstraints = false
        scopes.addTarget(self, action: #selector(scopeChanged), for: .valueChanged)
        view.addSubview(scopes)
        styleScopes()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (me: SearchCard, _: UITraitCollection) in me.styleScopes() }

        var cfg = UICollectionLayoutListConfiguration(appearance: .plain)
        cfg.backgroundColor = .systemBackground
        cfg.headerMode = .supplementary
        cfg.headerTopPadding = 8
        collection = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: cfg))
        collection.translatesAutoresizingMaskIntoConstraints = false
        collection.delegate = self
        collection.keyboardDismissMode = .onDrag
        view.addSubview(collection)

        NSLayoutConstraint.activate([
            scopes.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            scopes.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            scopes.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            collection.topAnchor.constraint(equalTo: scopes.bottomAnchor, constant: 6),
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let hit = self?.hits[id] else { return }
            cell.contentConfiguration = UIHostingConfiguration { HitRow(hit: hit) }.margins(.vertical, 0)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) {
            [weak self] cell, _, ip in
            guard let self, let section = self.source.sectionIdentifier(for: ip.section) else { return }
            var c = UIListContentConfiguration.plainHeader()
            c.text = self.titles[section]
            c.textProperties.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: 20, weight: .bold))
            c.textProperties.color = .label
            c.textProperties.transform = .none
            cell.contentConfiguration = c
            if let title = self.more[section] {
                var b = UIButton.Configuration.plain()
                b.title = title
                b.baseForegroundColor = UAccentTextColor()
                b.contentInsets = .zero
                let button = UIButton(configuration: b, primaryAction: UIAction { [weak self] _ in
                    guard let viber = self?.viber else { return }
                    USearchShowMore(viber, section)
                    self?.soon()
                })
                cell.accessories = [.customView(configuration: .init(customView: button, placement: .trailing(), reservedLayoutWidth: .actual))]
                headingAccessibility(cell, c.text, button)
            } else {
                cell.accessories = []
                headingAccessibility(cell, c.text, nil)
            }
        }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { cv, ip, id in
            cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: id)
        }
        source.supplementaryViewProvider = { cv, kind, ip in
            cv.dequeueConfiguredReusableSupplementary(using: header, for: ip)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: .UChatInfoChanged, object: nil)
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
        // Viber searches as the text changes and fills its pages when results arrive: follow it.
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.tick() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    // Keeps the last rows clear of the keyboard.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let kb = view.keyboardLayoutGuide.layoutFrame
        overlap = kb.height > 0 ? max(0, collection.frame.maxY - kb.minY) : 0
        if collection.contentInset.bottom != overlap {
            collection.contentInset.bottom = overlap
            collection.verticalScrollIndicatorInsets.bottom = overlap
        }
        if unavailableBottom?.constant != -overlap { unavailableBottom?.constant = -overlap }
    }

    // A segmented control keeps its size for every text size: let it grow, up to a limit.
    private func styleScopes() {
        let m = UIFontMetrics(forTextStyle: .subheadline)
        scopes.setTitleTextAttributes([.font: m.scaledFont(for: .systemFont(ofSize: 13, weight: .medium), maximumPointSize: 24, compatibleWith: traitCollection)], for: .normal)
        scopes.setTitleTextAttributes([.font: m.scaledFont(for: .systemFont(ofSize: 13, weight: .semibold), maximumPointSize: 24, compatibleWith: traitCollection)], for: .selected)
    }

    @objc private func scopeChanged() {
        guard let viber else { return }
        USearchSetScope(viber, scopes.selectedSegmentIndex)
        collection.setContentOffset(CGPoint(x: 0, y: -collection.adjustedContentInset.top), animated: false)
        soon()
    }

    @objc private func changed(_ n: Notification) {
        guard (n.object as AnyObject?) === viber else { return }
        soon()
    }

    private func soon() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pending = false
            self?.reload()
        }
    }

    private func tick() {
        guard let viber, let state = USearchState(viber) as? [String: Any] else { return }
        let sig = "\(state["query"] ?? "")|\(state["loading"] ?? "")|\(state["empty"] ?? "")|\(USearchScope(viber))|\(USearchShape(viber) ?? "")"
        if sig != signature { reload() }
        pickUpAvatars()
        view.setNeedsLayout()
    }

    private func reload() {
        guard let viber, isViewLoaded else { return }
        let state = USearchState(viber) as? [String: Any] ?? [:]
        let query = state["query"] as? String ?? ""
        let loading = (state["loading"] as? NSNumber)?.boolValue ?? false
        let empty = (state["empty"] as? NSNumber)?.boolValue ?? false
        signature = "\(query)|\(state["loading"] ?? "")|\(state["empty"] ?? "")|\(USearchScope(viber))|\(USearchShape(viber) ?? "")"

        let names = USearchScopes(viber) ?? []
        if names.count != scopes.numberOfSegments || names.enumerated().contains(where: { scopes.titleForSegment(at: $0.offset) != $0.element }) {
            scopes.removeAllSegments()
            for (i, t) in names.enumerated() { scopes.insertSegment(withTitle: t, at: i, animated: false) }
        }
        scopes.isHidden = names.count < 2
        let sel = USearchScope(viber)
        if sel >= 0, sel < scopes.numberOfSegments, scopes.selectedSegmentIndex != sel { scopes.selectedSegmentIndex = sel }

        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        var next: [String: Hit] = [:]
        titles = [:]
        more = [:]
        // Viber keeps the last rows in its table under its empty and loading views.
        let sections = empty || loading ? [] : USearchSections(viber) as? [[String: Any]] ?? []
        for sec in sections {
            guard let s = sec["section"] as? Int, let rows = sec["rows"] as? [[String: Any]] else { continue }
            var ids: [String] = []
            for r in rows {
                guard let name = r["name"] as? String, let row = r["row"] as? Int else { continue }
                let detail = r["detail"] as? String ?? ""
                var id = "\(s)|\(name)|\(detail)"
                while next[id] != nil { id += "\u{200B}" }
                var hit = Hit(id: id, section: s, row: row, name: name, detail: detail,
                              marks: (r["detailMarks"] as? [NSValue] ?? []).map(\.rangeValue),
                              verified: (r["verified"] as? NSNumber)?.boolValue ?? false,
                              button: (r["button"] as? NSNumber)?.boolValue ?? false, avatar: nil)
                if let a = r["avatar"] as? UIImage { avatars[hit.key] = a }
                hit.avatar = avatars[hit.key]
                next[id] = hit
                ids.append(id)
            }
            guard !ids.isEmpty else { continue }
            titles[s] = sec["title"] as? String
            more[s] = sec["more"] as? String
            snap.appendSections([s])
            snap.appendItems(ids, toSection: s)
        }
        hits = next
        snap.reconfigureItems(snap.itemIdentifiers)
        snap.reloadSections(snap.sectionIdentifiers)
        source.apply(snap, animatingDifferences: false)

        // Nothing found, or still searching: the system's own views, as Messages shows them.
        if next.isEmpty && loading {
            showUnavailable(.loading())
        } else if next.isEmpty && empty {
            var c = UIContentUnavailableConfiguration.search()
            if !query.isEmpty { c.text = "No Results for \u{201C}\(query)\u{201D}" }
            showUnavailable(c)
        } else {
            showUnavailable(nil)
        }
    }

    // The system's view in the part of the list the keyboard leaves visible.
    private func showUnavailable(_ c: UIContentUnavailableConfiguration?) {
        guard let c else {
            unavailableBox?.removeFromSuperview()
            unavailableBox = nil
            unavailableBottom = nil
            return
        }
        if let shown = unavailableBox?.subviews.first as? UIContentUnavailableView {
            shown.configuration = c
            return
        }
        // Over the list rather than its background view, so swiping with VoiceOver reaches it.
        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false
        let v = UIContentUnavailableView(configuration: c)
        v.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(v)
        let bottom = v.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -overlap)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: box.topAnchor),
            v.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            v.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            bottom,
        ])
        unavailableBottom = bottom
        view.insertSubview(box, aboveSubview: collection)
        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: collection.topAnchor),
            box.bottomAnchor.constraint(equalTo: collection.bottomAnchor),
            box.leadingAnchor.constraint(equalTo: collection.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: collection.trailingAnchor),
        ])
        unavailableBox = box
    }

    private func pickUpAvatars() {
        guard let loaded = USearchLoadedAvatars() as? [String: UIImage], !loaded.isEmpty else { return }
        var changed: [String] = []
        for (key, img) in loaded {
            avatars[key] = img
            for (id, h) in hits where h.key == key {
                hits[id]?.avatar = img
                changed.append(id)
            }
        }
        guard !changed.isEmpty else { return }
        var snap = source.snapshot()
        snap.reconfigureItems(changed.filter { snap.indexOfItem($0) != nil })
        source.apply(snap, animatingDifferences: false)
    }

    func scrollViewDidScroll(_ sv: UIScrollView) {
        guard let viber, sv.contentSize.height > sv.bounds.height,
              sv.contentOffset.y + sv.bounds.height > sv.contentSize.height - 400 else { return }
        USearchLoadMore(viber)
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let viber, let id = source.itemIdentifier(for: ip), let hit = hits[id] else { return }
        USearchOpen(viber, hit.section, hit.row)
    }
}

@_cdecl("USearchCard")
public func USearchCard(_ viber: UIViewController) -> UIViewController? {
    guard #available(iOS 17.0, *) else { return nil }
    let card = SearchCard()
    card.viber = viber
    return card
}

// The field is empty: Viber's suggestions as a row of recent chats (pictures with names, as
// suggestions show in Spotlight) and the recent searches as a list with Clear in its header.
private struct Pick: Identifiable {
    let id: Int
    let name: String
    var avatar: UIImage?
}

private struct RecentChats: View {
    let picks: [Pick]
    let open: (Int) -> Void
    @ScaledMetric(relativeTo: .caption) private var side: CGFloat = 56

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(picks) { p in
                    Button { open(p.id) } label: {
                        VStack(spacing: 6) {
                            Group {
                                if let a = p.avatar { Image(uiImage: a).resizable().scaledToFill() } else { Monogram(name: p.name) }
                            }
                            .frame(width: min(side, 84), height: min(side, 84))
                            .clipShape(Circle())
                            Text(p.name)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .frame(width: min(side, 84) + 12)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(p.name)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }
}

@available(iOS 17.0, *)
private final class SuggestCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var groups: [[String: Any]] = []
    private var hits: [String: Hit] = [:]
    private var items: [String: (section: Int, row: Int, item: Int)] = [:]
    private var avatars: [String: UIImage] = [:]
    private var signature = ""
    private var timer: Timer?
    private var pending = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        var cfg = UICollectionLayoutListConfiguration(appearance: .plain)
        cfg.backgroundColor = .systemBackground
        cfg.headerMode = .supplementary
        cfg.headerTopPadding = 8
        cfg.itemSeparatorHandler = { [weak self] ip, c in
            var c = c
            if self?.groups[safe: ip.section]?["kind"] as? String == "chats", self?.traitCollection.preferredContentSizeCategory.isAccessibilityCategory == false {
                c.bottomSeparatorVisibility = .hidden
            }
            return c
        }
        cfg.trailingSwipeActionsConfigurationProvider = { [weak self] ip in
            guard let self, let viber = self.viber, let id = self.source.itemIdentifier(for: ip), let at = self.items[id], at.item < 0 else { return nil }
            return USuggestSwipe(viber, at.section, at.row)
        }
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: cfg))
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.delegate = self
        collection.keyboardDismissMode = .onDrag
        view.addSubview(collection)

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, ip, id in
            guard let self else { return }
            if id.hasPrefix("chats|"), let g = self.groups[safe: ip.section], let rows = g["rows"] as? [[String: Any]] {
                let picks = rows.enumerated().map { i, r in
                    let name = r["name"] as? String ?? ""
                    return Pick(id: i, name: name, avatar: (r["avatar"] as? UIImage) ?? self.avatars[name + "|" + (r["detail"] as? String ?? "")])
                }
                cell.contentConfiguration = UIHostingConfiguration {
                    RecentChats(picks: picks) { [weak self] i in
                        guard let self, let viber = self.viber, let r = rows[safe: i] else { return }
                        USuggestOpen(viber, r["section"] as? Int ?? 0, r["row"] as? Int ?? 0, r["item"] as? Int ?? 0)
                    }
                }
                .margins(.all, 0)
                cell.backgroundConfiguration = .clear()
            } else if let hit = self.hits[id] {
                cell.contentConfiguration = UIHostingConfiguration { HitRow(hit: hit) }.margins(.vertical, 0)
                cell.backgroundConfiguration = nil
            }
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) {
            [weak self] cell, _, ip in
            guard let self, let g = self.groups[safe: ip.section] else { return }
            var c = UIListContentConfiguration.plainHeader()
            c.text = g["title"] as? String
            c.textProperties.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: 20, weight: .bold))
            c.textProperties.color = .label
            c.textProperties.transform = .none
            cell.contentConfiguration = c
            if let title = g["action"] as? String, let s = g["section"] as? Int, let r = g["row"] as? Int {
                var b = UIButton.Configuration.plain()
                b.title = title.capitalized(with: .current)
                b.baseForegroundColor = UAccentTextColor()
                b.contentInsets = .zero
                let button = UIButton(configuration: b, primaryAction: UIAction { [weak self] _ in
                    guard let viber = self?.viber else { return }
                    USuggestAction(viber, s, r)
                    self?.soon()
                })
                cell.accessories = [.customView(configuration: .init(customView: button, placement: .trailing(), reservedLayoutWidth: .actual))]
                headingAccessibility(cell, c.text, button)
            } else {
                cell.accessories = []
                headingAccessibility(cell, c.text, nil)
            }
        }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { cv, ip, id in
            cv.dequeueConfiguredReusableCell(using: cell, for: ip, item: id)
        }
        source.supplementaryViewProvider = { cv, _, ip in cv.dequeueConfiguredReusableSupplementary(using: header, for: ip) }
        NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: .UChatInfoChanged, object: nil)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (me: SuggestCard, _: UITraitCollection) in me.reload() }
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let viber = self.viber else { return }
            if (USuggestShape(viber) ?? "") != self.signature { self.reload() }
            self.pickUpAvatars()
            self.view.setNeedsLayout()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let kb = view.keyboardLayoutGuide.layoutFrame
        let overlap = kb.height > 0 ? max(0, view.bounds.maxY - kb.minY - view.safeAreaInsets.bottom) : 0
        if collection.contentInset.bottom != overlap {
            collection.contentInset.bottom = overlap
            collection.verticalScrollIndicatorInsets.bottom = overlap
        }
    }

    @objc private func changed(_ n: Notification) {
        guard (n.object as AnyObject?) === viber else { return }
        soon()
    }

    private func soon() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pending = false
            self?.reload()
        }
    }

    private func reload() {
        guard let viber, isViewLoaded else { return }
        signature = USuggestShape(viber) ?? ""
        groups = USuggestGroups(viber) as? [[String: Any]] ?? []
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        var nextHits: [String: Hit] = [:]
        var nextItems: [String: (section: Int, row: Int, item: Int)] = [:]
        for (gi, g) in groups.enumerated() {
            snap.appendSections([gi])
            let rows = g["rows"] as? [[String: Any]] ?? []
            for r in rows {
                let name = r["name"] as? String ?? "", detail = r["detail"] as? String ?? ""
                if let a = r["avatar"] as? UIImage { avatars[name + "|" + detail] = a }
            }
            // At accessibility sizes the names have no room side by side: the chats become rows.
            let ax = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            if g["kind"] as? String == "chats" && !ax {
                let id = "chats|\(gi)|" + rows.map { $0["name"] as? String ?? "" }.joined(separator: ",")
                snap.appendItems([id], toSection: gi)
                continue
            }
            for r in rows {
                guard let name = r["name"] as? String, let s = r["section"] as? Int, let row = r["row"] as? Int else { continue }
                let detail = r["detail"] as? String ?? ""
                var id = "\(s)|\(row)|\(r["item"] as? Int ?? -1)|\(name)|\(detail)"
                while nextHits[id] != nil { id += "\u{200B}" }
                nextHits[id] = Hit(id: id, section: s, row: row, name: name, detail: detail, marks: [],
                                   verified: (r["verified"] as? NSNumber)?.boolValue ?? false, button: false,
                                   avatar: avatars[name + "|" + detail])
                nextItems[id] = (s, row, r["item"] as? Int ?? -1)
                snap.appendItems([id], toSection: gi)
            }
        }
        hits = nextHits
        items = nextItems
        snap.reconfigureItems(snap.itemIdentifiers)
        snap.reloadSections(snap.sectionIdentifiers)
        source.apply(snap, animatingDifferences: false)
    }

    private func pickUpAvatars() {
        guard let loaded = USearchLoadedAvatars() as? [String: UIImage], !loaded.isEmpty else { return }
        for (key, img) in loaded { avatars[key] = img }
        reload()
    }

    func collectionView(_ cv: UICollectionView, shouldHighlightItemAt ip: IndexPath) -> Bool {
        guard let id = source.itemIdentifier(for: ip) else { return false }
        return !id.hasPrefix("chats|")
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let viber, let id = source.itemIdentifier(for: ip), let at = items[id] else { return }
        USuggestOpen(viber, at.section, at.row, at.item)
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

@_cdecl("USuggestCard")
public func USuggestCard(_ viber: UIViewController) -> UIViewController? {
    guard #available(iOS 17.0, *) else { return nil }
    let card = SuggestCard()
    card.viber = viber
    return card
}
