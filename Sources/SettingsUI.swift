// SPDX-License-Identifier: GPL-3.0-or-later
// Unslop's settings drawn by SwiftUI: inset grouped lists, system toggles, navigation
// links and alerts, so the screens are Apple's own components with Liquid Glass bars.
// What the rows are and what they do comes from the spec in Settings.m.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private let repoURL = URL(string: "https://github.com/phanxne/Unslop")!

// MARK: - spec

private struct Row: Identifiable {
    let id: Int
    let d: NSDictionary
    var title: String { d["title"] as? String ?? "" }
    var detail: String? { (d["detail"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    var key: String? { d["key"] as? String }
    var action: String? { d["action"] as? String }
    var value: String? { d["value"] as? String }
    var symbol: String? { d["symbol"] as? String }
    var tint: Color { (d["tint"] as? UIColor).map { Color(uiColor: $0) } ?? .gray }
    var sections: [Any]? { d["sections"] as? [Any] }
}

private struct Sec: Identifiable {
    let id: Int
    let title: String?
    let footer: String?
    let rows: [Row]
}

private func parse(_ spec: [Any]) -> [Sec] {
    spec.compactMap { $0 as? NSDictionary }.enumerated().map { i, s in
        let rows = (s["rows"] as? [NSDictionary]) ?? []
        return Sec(id: i, title: s["title"] as? String, footer: s["footer"] as? String,
                   rows: rows.enumerated().map { Row(id: $0.offset, d: $0.element) })
    }
}

// MARK: - state shared by all pages

/// Preferences live in Unslop's defaults; this only tells SwiftUI when one changed.
private final class Store: ObservableObject {
    weak var host: UIViewController?

    func flag(_ key: String) -> Binding<Bool> {
        Binding(get: { UPref(key) }, set: { self.objectWillChange.send(); UPrefSet(key, $0) })
    }

    var accentID: String { UAccentID() ?? "viber" }

    func setAccent(_ id: String) {
        objectWillChange.send()
        UPrefSetString("theme.accent", id)
    }

    var switchID: String { USwitchID() ?? "green" }

    func setSwitch(_ id: String) {
        objectWillChange.send()
        UPrefSetString("theme.switch", id)
    }

    /// Name of a switch color choice for the row's value.
    var switchName: String { switchID == "accent" ? "Accent Color" : (UAccentNameFor(switchID) ?? "") }

    /// The screen on top, to present system sheets that SwiftUI has no view for.
    var top: UIViewController? {
        var v = host?.view.window?.rootViewController
        while let p = v?.presentedViewController { v = p }
        return v
    }
}

/// A UIKit screen of Unslop's (tab editor, app icon, seen exceptions) inside a link.
private struct Screen: UIViewControllerRepresentable {
    let make: () -> UIViewController
    func makeUIViewController(context: Context) -> UIViewController { make() }
    func updateUIViewController(_ vc: UIViewController, context: Context) {}
}

// MARK: - pages
//
// Links push onto Viber's UIKit navigation stack, and a page pushed that way does not
// inherit the environment: every destination gets the store passed on explicitly.

private struct Tile: View {
    let symbol: String
    let tint: Color
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 29
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: side * 0.24, style: .continuous))
    }
}

private struct Page: View {
    let title: String
    let sections: [Sec]
    var modal = false
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var askQuit = false
    @State private var importing = false
    @State private var askRestore = false
    @State private var backingUp = false
    @State private var failure: (title: String, message: String)?

    var body: some View {
        List {
            ForEach(sections) { s in
                Section {
                    ForEach(s.rows) { row($0) }
                } header: {
                    if let t = s.title { Text(t) }
                } footer: {
                    if let f = s.footer { Text(f) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(modal ? .large : .inline)
        .toolbar {
            if modal {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { store.host?.dismiss(animated: true) }
                }
            }
        }
        .alert("Quit Viber?", isPresented: $askQuit) {
            Button("Cancel", role: .cancel) {}
            Button("Quit", role: .destructive) { exit(0) }
        } message: {
            Text("Viber closes now. Open it again to apply your changes.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var err: NSError?
            if UStageRestore(url, &err) {
                askRestore = true
            } else {
                failure = ("Can't Restore Backup", err?.localizedDescription ?? "An unknown error occurred.")
            }
        }
        .alert("Restore Chats?", isPresented: $askRestore) {
            Button("Cancel", role: .cancel) {
                let pending = NSHomeDirectory() + "/Library/UnslopPending/restore.unslopbak"
                try? FileManager.default.removeItem(atPath: pending)
            }
            Button("Restore and Quit", role: .destructive) { exit(0) }
        } message: {
            Text("This replaces the chats and settings in this app with the backup. Viber closes now; open it again to finish.")
        }
        .alert(failure?.title ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure?.message ?? "")
        }
    }

    @ViewBuilder
    private func row(_ r: Row) -> some View {
        if let sub = r.sections {
            NavigationLink {
                Page(title: r.title, sections: parse(sub)).environmentObject(store)
            } label: {
                Label { Text(r.title) } icon: { Tile(symbol: r.symbol ?? "gear", tint: r.tint) }
            }
        } else if let key = r.key {
            Toggle(isOn: store.flag(key)) {
                Text(r.title)
                if let d = r.detail { Text(d) }
            }
            .tint(Color(uiColor: USwitchColor()))
        } else if let v = r.value {
            LabeledContent(r.title, value: v)
        } else if let a = r.action {
            action(r, a)
        }
    }

    @ViewBuilder
    private func action(_ r: Row, _ a: String) -> some View {
        switch a {
        case "edittabs":
            NavigationLink {
                Screen(make: { UTabEditorController() }).ignoresSafeArea().navigationTitle(r.title)
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                Label { Text(r.title) } icon: { Tile(symbol: r.symbol ?? "dock.rectangle", tint: r.tint) }
            }
        case "accent":
            NavigationLink {
                AccentPage().environmentObject(store)
            } label: {
                LabeledContent(r.title, value: UAccentNameFor(store.accentID) ?? "")
            }
        case "switch":
            NavigationLink {
                SwitchColorPage().environmentObject(store)
            } label: {
                LabeledContent(r.title, value: store.switchName)
            }
        case "appicon":
            NavigationLink(r.title.replacingOccurrences(of: "…", with: "")) {
                Screen(make: { UAppIconController() }).ignoresSafeArea().navigationTitle("App Icon")
                    .navigationBarTitleDisplayMode(.inline)
            }
        case "seenexceptions":
            NavigationLink(r.title.replacingOccurrences(of: "…", with: "")) {
                Screen(make: { USeenExceptionsController() }).ignoresSafeArea().navigationTitle("Seen Exceptions")
                    .navigationBarTitleDisplayMode(.inline)
            }
        case "backup":
            Button {
                backUp()
            } label: {
                HStack {
                    Text(r.title)
                    if backingUp { Spacer(); ProgressView() }
                }
            }
            .disabled(backingUp)
        case "restore":
            Button(r.title) { importing = true }
        case "export":
            Button(r.title) { if let t = store.top { UExportSettings(t) } }
        case "import":
            Button(r.title) { if let t = store.top { UImportSettings(t) } }
        case "source":
            Link(destination: repoURL) {
                LabeledContent(r.title) { Image(systemName: "arrow.up.forward.square") }
            }
        case "quit":
            Button(r.title, role: .destructive) { askQuit = true }
                .frame(maxWidth: .infinity)
        default:
            Text(r.title)
        }
    }

    private func backUp() {
        backingUp = true
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSError?
            let url = UCreateBackup(&err)
            DispatchQueue.main.async {
                backingUp = false
                guard let url else {
                    failure = ("Backup Failed", err?.localizedDescription ?? "An unknown error occurred.")
                    return
                }
                // The system share sheet: Files, iCloud Drive, AirDrop.
                let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                share.popoverPresentationController?.sourceView = store.top?.view
                store.top?.present(share, animated: true)
            }
        }
    }
}

/// Viber's purple, the iOS system colors, or any color from the system color picker.
private struct AccentPage: View {
    @EnvironmentObject private var store: Store
    private let presets = UAccentPresets().compactMap { p -> (id: String, name: String, color: UIColor)? in
        guard p.count == 3, let id = p[0] as? String, let name = p[1] as? String, let c = p[2] as? UIColor else { return nil }
        return (id, name, c)
    }

    private var custom: Binding<Color> {
        Binding(get: { Color(uiColor: savedColor(store.accentID.hasPrefix("#") ? store.accentID : "viber")) },
                set: { color in if let hex = hexOf(UIColor(color)) { store.setAccent(hex) } })
    }

    var body: some View {
        List {
            if let viber = presets.first {
                Section {
                    choice(viber)
                } footer: {
                    Text("Viber's own purple, left unchanged.")
                }
            }
            Section("System Colors") {
                ForEach(presets.dropFirst(), id: \.id) { choice($0) }
            }
            Section {
                ColorPicker(selection: custom, supportsOpacity: false) {
                    HStack {
                        Text("Custom")
                        if store.accentID.hasPrefix("#") {
                            Spacer()
                            Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                        }
                    }
                }
            } footer: {
                Text("Buttons, links, badges, outgoing bubbles and Viber's purple icons take this color. Applies the next time Viber launches.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Accent Color")
        .navigationBarTitleDisplayMode(.inline)
        .selectionHaptic(store.accentID)
    }

    private func choice(_ p: (id: String, name: String, color: UIColor)) -> some View {
        Button {
            store.setAccent(p.id)
        } label: {
            HStack {
                Label {
                    Text(p.name).foregroundStyle(Color.primary)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(Color(uiColor: p.color))
                }
                Spacer()
                if store.accentID == p.id {
                    Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                }
            }
        }
    }
}

/// One color for every switch: system green as in iOS, the accent, a system color or a custom one.
private struct SwitchColorPage: View {
    @EnvironmentObject private var store: Store
    private let presets = UAccentPresets().compactMap { p -> (id: String, name: String, color: UIColor)? in
        guard p.count == 3, let id = p[0] as? String, let name = p[1] as? String, let c = p[2] as? UIColor else { return nil }
        return id == "viber" ? nil : (id, name, c)
    }

    private var custom: Binding<Color> {
        Binding(get: { Color(uiColor: savedColor(store.switchID == "accent" ? store.accentID : store.switchID)) },
                set: { color in if let hex = hexOf(UIColor(color)) { store.setSwitch(hex) } })
    }

    var body: some View {
        List {
            Section {
                choice("accent", "Accent Color", UAccentColorFor(store.accentID))
            } footer: {
                Text("Switches follow the accent color.")
            }
            Section("System Colors") {
                ForEach(presets, id: \.id) { choice($0.id, $0.name, $0.color) }
            }
            Section {
                ColorPicker(selection: custom, supportsOpacity: false) {
                    HStack {
                        Text("Custom")
                        if store.switchID.hasPrefix("#") {
                            Spacer()
                            Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                        }
                    }
                }
            } footer: {
                Text("Every switch in Viber and Unslop takes this color. Green is the iOS default. Applies the next time Viber launches.")
            }
            Section("Preview") {
                Toggle("Example", isOn: .constant(true)).tint(Color(uiColor: USwitchColor()))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Switch Color")
        .navigationBarTitleDisplayMode(.inline)
        .selectionHaptic(store.switchID)
    }

    private func choice(_ id: String, _ name: String, _ color: UIColor) -> some View {
        Button {
            store.setSwitch(id)
        } label: {
            HStack {
                Label {
                    Text(name).foregroundStyle(Color.primary)
                } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(Color(uiColor: color))
                }
                Spacer()
                if store.switchID == id {
                    Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                }
            }
        }
    }
}

/// The color of a saved choice as it was saved, which is what a color picker edits: with
/// Increase Contrast UAccentColorFor gives a darker or lighter shade, and a picker opened on
/// that would save the shade in place of the chosen color.
private func savedColor(_ id: String) -> UIColor {
    UAccentColorFor(id).resolvedColor(with: UITraitCollection(accessibilityContrast: .normal))
}

private func hexOf(_ c: UIColor) -> String? {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    let light = c.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
    guard light.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
}

private extension View {
    @ViewBuilder func selectionHaptic<T: Equatable>(_ trigger: T) -> some View {
        if #available(iOS 17, *) { sensoryFeedback(.selection, trigger: trigger) } else { self }
    }
}

// MARK: - entry point for Objective-C

/// Unslop's settings as a view controller: pushed onto Viber's navigation stack from the
/// Unslop row in Viber's Settings, or (modal) as the root of a sheet with a Done button.
@_cdecl("USwiftSettings")
public func USwiftSettings(_ modal: Bool) -> UIViewController {
    let store = Store()
    let page = Page(title: "Unslop", sections: parse(USettingsSpec()), modal: modal)
    let vc = UIHostingController(rootView: AnyView(page.environmentObject(store)))
    vc.title = "Unslop"
    store.host = vc
    return vc
}
