// SPDX-License-Identifier: GPL-3.0-or-later
// Native settings tab: the More tab drawn as the Settings app from Viber's own rows
// (More.m). A profile row on top, Viber's groups as inset grouped rows with their icon
// tiles, and Unslop at the end.
import SwiftUI
import UIKit

private struct Item {
    let id: String
    let section: Int
    let row: Int
    let title: String
    let subtitle: String?
    let value: String?
    let icon: UIImage?
}

private struct ProfileRow: View {
    let name: String
    let detail: String?
    let avatar: UIImage?

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let avatar {
                    Image(uiImage: avatar).resizable().scaledToFill()
                } else {
                    Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
                }
            }
            .frame(width: 60, height: 60)
            .clipShape(Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.title2.weight(.semibold)).foregroundStyle(.primary)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows your profile")
    }
}

private final class MoreCard: UIViewController, UICollectionViewDelegate {
    weak var viber: UIViewController?
    private var collection: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<Int, String>!
    private var items: [String: Item] = [:]
    private var profile: [String: Any] = [:]
    private var pending = false

    private lazy var qrItem: UIBarButtonItem = {
        let b = UIBarButtonItem(title: "QR Code", image: UIImage(systemName: "qrcode"), primaryAction: UIAction { [weak self] _ in
            if let v = self?.viber { UMoreQR(v) }
        })
        b.accessibilityLabel = "QR Code"
        return b
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        let layout = UICollectionViewCompositionalLayout { _, env in
            NSCollectionLayoutSection.list(using: UICollectionLayoutListConfiguration(appearance: .insetGrouped), layoutEnvironment: env)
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

    // Called by More.m after Viber appears or lays out: the Settings app's title and bar.
    @objc func unslopSync() {
        guard let viber else { return }
        let item = viber.navigationItem
        if item.title != "Settings" { item.title = "Settings" }
        if item.largeTitleDisplayMode != .always { item.largeTitleDisplayMode = .always }
        if let bar = viber.navigationController?.navigationBar, !bar.prefersLargeTitles {
            bar.prefersLargeTitles = true
            bar.sizeToFit()
        }
        if item.rightBarButtonItems?.first !== qrItem { item.rightBarButtonItems = [qrItem] }
        if item.leftBarButtonItems?.isEmpty == false { item.leftBarButtonItems = nil }
        if viber.contentScrollView(for: .top) !== collection { viber.setContentScrollView(collection, for: [.top, .bottom]) }
    }

    private func reload() {
        guard let viber else { return }
        profile = UMoreProfile(viber) as? [String: Any] ?? [:]
        items = [:]
        var snap = NSDiffableDataSourceSnapshot<Int, String>()
        snap.appendSections([0])
        snap.appendItems(["profile"], toSection: 0)
        let groups = UMoreSections(viber) as? [[[String: Any]]] ?? []
        for (i, g) in groups.enumerated() {
            var ids: [String] = []
            for r in g {
                let s = r["section"] as? Int ?? 0, row = r["row"] as? Int ?? 0
                let it = Item(id: "\(s).\(row)", section: s, row: row, title: r["title"] as? String ?? "",
                              subtitle: r["subtitle"] as? String, value: r["value"] as? String, icon: r["icon"] as? UIImage)
                items[it.id] = it
                ids.append(it.id)
            }
            snap.appendSections([i + 1])
            snap.appendItems(ids, toSection: i + 1)
        }
        snap.appendSections([groups.count + 1])
        snap.appendItems(["unslop"], toSection: groups.count + 1)
        snap.reconfigureItems(snap.itemIdentifiers)
        source.apply(snap, animatingDifferences: false)
    }

    private func configure(_ cell: UICollectionViewListCell, _ id: String) {
        cell.accessories = [.disclosureIndicator()]
        if id == "profile" {
            cell.contentConfiguration = UIHostingConfiguration {
                ProfileRow(name: profile["name"] as? String ?? "Profile", detail: profile["detail"] as? String,
                           avatar: profile["avatar"] as? UIImage)
            }
            return
        }
        var c = UIListContentConfiguration.cell()
        if id == "unslop" {
            c.text = "Unslop"
            c.image = UTileImage("puzzlepiece.extension.fill@indigo", 29) ?? UIImage(systemName: "puzzlepiece.extension")
        } else if let it = items[id] {
            c = it.subtitle == nil ? .cell() : .subtitleCell()
            c.text = it.title
            c.secondaryText = it.subtitle
            c.secondaryTextProperties.color = .secondaryLabel
            c.image = it.icon
            if let v = it.value {
                cell.accessories = [.label(text: v, options: .init(tintColor: .secondaryLabel)), .disclosureIndicator()]
            }
        }
        c.imageProperties.maximumSize = CGSize(width: 29, height: 29)
        c.imageProperties.reservedLayoutSize = CGSize(width: 29, height: 29)
        cell.contentConfiguration = c
    }

    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        cv.deselectItem(at: ip, animated: true)
        guard let viber, let id = source.itemIdentifier(for: ip) else { return }
        switch id {
        case "profile":
            UMoreOpenProfile(viber)
        case "unslop":
            let s = USwiftSettings(false)
            if let nav = viber.navigationController { nav.pushViewController(s, animated: true) } else { viber.present(s, animated: true) }
        default:
            if let it = items[id] { UMoreSelect(viber, it.section, it.row) }
        }
    }
}

@_cdecl("UMoreCard")
public func UMoreCard(_ viber: UIViewController) -> UIViewController {
    let card = MoreCard()
    card.viber = viber
    return card
}
