// SPDX-License-Identifier: GPL-3.0-or-later
// Native chat list: Viber's Chats drawn as the Messages conversation list, from Viber's own
// rows (Chats.m). A stock plain list of Messages rows: an unread dot, the picture, the name
// with the time and a chevron, two lines of preview. Swipe actions and the context menu are
// Viber's own.
import SwiftUI
import UIKit

private struct Chat {
    let id: String
    let section: Int
    let row: Int
    let name: String
    let preview: String
    let date: String
    let unread: Bool
    let muted: Bool
    let verified: Bool
    var avatar: UIImage?
}

private struct ChatRow: View {
    let chat: Chat
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .body) private var avatarSide: CGFloat = 45

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Circle()
                .fill(.tint)
                .frame(width: 10, height: 10)
                .opacity(chat.unread ? 1 : 0)
                .frame(width: 22)
            avatar
                .frame(width: avatarSide, height: avatarSide)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                if size.isAccessibilitySize {
                    Text(chat.name).font(.headline).lineLimit(2)
                    HStack(spacing: 4) {
                        Text(chat.date).font(.subheadline).foregroundStyle(.secondary)
                        marks
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(chat.name).font(.headline).lineLimit(1)
                        marks
                        Spacer(minLength: 6)
                        Text(chat.date).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(chat.preview.isEmpty ? " " : chat.preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(size.isAccessibilitySize ? 3 : 2, reservesSpace: !size.isAccessibilitySize)
            }
            .padding(.leading, 12)
            .alignmentGuide(.listRowSeparatorLeading) { d in d[.leading] }
        }
        .padding(.vertical, 6)
        .padding(.trailing, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([chat.unread ? "Unread" : nil, chat.name, chat.muted ? "Muted" : nil, chat.preview, chat.date]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var avatar: some View {
        if let a = chat.avatar {
            Image(uiImage: a).resizable().scaledToFill()
        } else {
            ZStack {
                Circle().fill(Color(.systemGray3))
                Text(initials(chat.name))
                    .font(.system(size: avatarSide * 0.4, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
    }

    @ViewBuilder private var marks: some View {
        if chat.verified {
            Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        if chat.muted {
            Image(systemName: "bell.slash.fill").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}

private func initials(_ name: String) -> String {
    let words = name.split(separator: " ").filter { $0.first?.isLetter == true }
    return words.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
}

private final class ChatsCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var chats: [String: Chat] = [:]
    private var avatars: [String: UIImage] = [:]
    private var pending = false
    private var avatarTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        var cfg = UICollectionLayoutListConfiguration(appearance: .plain)
        cfg.backgroundColor = .systemBackground
        cfg.itemSeparatorHandler = { ip, c in
            var c = c
            if ip.item == 0 { c.topSeparatorVisibility = .hidden }
            return c
        }
        cfg.trailingSwipeActionsConfigurationProvider = { [weak self] ip in self?.swipe(ip, leading: false) }
        cfg.leadingSwipeActionsConfigurationProvider = { [weak self] ip in self?.swipe(ip, leading: true) }
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: cfg))
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.delegate = self
        view.addSubview(collection)
        view.backgroundColor = .systemBackground

        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let chat = self?.chats[id] else { return }
            cell.contentConfiguration = UIHostingConfiguration { ChatRow(chat: chat) }
                .margins(.leading, 0)
                .margins(.vertical, 0)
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
        // Pictures arrive after the rows: pick them up for a while.
        avatarTimer?.invalidate()
        var ticks = 0
        avatarTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] t in
            ticks += 1
            self?.pickUpAvatars()
            if ticks > 12 { t.invalidate() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        avatarTimer?.invalidate()
    }

    @objc private func changed(_ n: Notification) {
        guard (n.object as AnyObject?) === viber, !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.pending = false
            self?.reload()
        }
    }

    // Called by Chats.m after Viber appears or lays out.
    @objc func unslopSync() {
        guard let viber else { return }
        if viber.contentScrollView(for: .top) !== collection { viber.setContentScrollView(collection, for: [.top, .bottom]) }
    }

    private func reload() {
        guard let viber else { return }
        var ids: [String] = []
        var next: [String: Chat] = [:]
        let n = UChatsCount(viber)
        for i in 0..<n {
            guard let r = UChatsRow(viber, i) as? [String: Any], (r["hidden"] as? NSNumber)?.boolValue != true,
                  let name = r["name"] as? String else { continue }
            let s = r["section"] as? Int ?? 0, row = r["row"] as? Int ?? i
            if let a = r["avatar"] as? UIImage { avatars[name] = a }
            // Identity by name and position: the same chat moving up is a new row, which keeps
            // the list in Viber's order without reading Viber's model.
            var id = name
            while next[id] != nil { id += "\u{200B}" }
            next[id] = Chat(id: id, section: s, row: row, name: name, preview: r["preview"] as? String ?? "",
                            date: r["date"] as? String ?? "", unread: (r["unread"] as? NSNumber)?.boolValue ?? false,
                            muted: (r["muted"] as? NSNumber)?.boolValue ?? false,
                            verified: (r["verified"] as? NSNumber)?.boolValue ?? false, avatar: avatars[name])
            ids.append(id)
        }
        chats = next
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        snap.appendSections([0])
        snap.appendItems(ids, toSection: 0)
        snap.reconfigureItems(ids)
        source.apply(snap, animatingDifferences: false)
    }

    private func pickUpAvatars() {
        guard let loaded = UChatsLoadedAvatars() as? [String: UIImage], !loaded.isEmpty else { return }
        var changed: [String] = []
        for (name, img) in loaded {
            avatars[name] = img
            for (id, c) in chats where c.name == name {
                chats[id]?.avatar = img
                changed.append(id)
            }
        }
        guard !changed.isEmpty else { return }
        var snap = source.snapshot()
        snap.reconfigureItems(changed.filter { snap.indexOfItem($0) != nil })
        source.apply(snap, animatingDifferences: false)
    }

    func scrollViewDidScroll(_ sv: UIScrollView) {
        // Near the end of what Viber has loaded: let it fetch older chats.
        guard let viber, sv.contentSize.height > 0,
              sv.contentOffset.y + sv.bounds.height > sv.contentSize.height - 600 else { return }
        UChatsLoadMore(viber)
    }

    private func chat(at ip: IndexPath) -> Chat? {
        guard let id = source.itemIdentifier(for: ip) else { return nil }
        return chats[id]
    }

    private func swipe(_ ip: IndexPath, leading: Bool) -> UISwipeActionsConfiguration? {
        guard let viber, let c = chat(at: ip) else { return nil }
        return UChatsSwipe(viber, c.section, c.row, leading)
    }

    func collectionView(_ cv: UICollectionView, contextMenuConfigurationForItemsAt ips: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let viber, let ip = ips.first, let c = chat(at: ip) else { return nil }
        if let own = UChatsMenu(viber, c.section, c.row) { return own }
        // Viber's list has no menu of its own: offer its swipe actions there, as Messages does.
        let all = [true, false].flatMap { UChatsSwipe(viber, c.section, c.row, $0)?.actions ?? [] }
        let actions = all.filter { $0.style != .destructive } + all.filter { $0.style == .destructive }   // Delete last
        guard !actions.isEmpty else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak cv] _ in
            UIMenu(children: actions.map { a in
                UIAction(title: a.title ?? "", image: a.image, attributes: a.style == .destructive ? .destructive : []) { _ in
                    let host = cv?.cellForItem(at: ip) ?? UIView()
                    a.handler(a, host) { _ in }
                }
            })
        }
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let viber, let c = chat(at: ip) else { return }
        UChatsOpen(viber, c.section, c.row)
    }
}

// The search tab's screen: Viber's own search controller, moved here from the chat list,
// which then has no search field of its own (search has its own tab).
private final class SearchHost: UIViewController {
    weak var chats: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Search"
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .always
        definesPresentationContext = true
    }

    private var watch: Timer?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Viber opens a chat picked here on the Chats tab's stack: show that tab when it does.
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let chats = self?.chats, let nav = chats.navigationController, nav.topViewController !== chats else { return }
            self?.watch?.invalidate()
            UChatsShowChats()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        watch?.invalidate()
        if let sc = navigationItem.searchController, sc.isActive { sc.isActive = false }
    }
}

@_cdecl("UChatsSearchHost")
public func UChatsSearchHost(_ chats: UIViewController) -> UIViewController {
    let host = SearchHost()
    host.chats = chats
    if let sc = chats.navigationItem.searchController {
        chats.navigationItem.searchController = nil
        host.navigationItem.searchController = sc
        host.navigationItem.hidesSearchBarWhenScrolling = false
    }
    let nav = UINavigationController(rootViewController: host)
    nav.navigationBar.prefersLargeTitles = true
    return nav
}

@_cdecl("UChatsCard")
public func UChatsCard(_ viber: UIViewController) -> UIViewController {
    let card = ChatsCard()
    card.viber = viber
    return card
}
