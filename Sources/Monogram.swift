// SPDX-License-Identifier: GPL-3.0-or-later
// The Contacts-style monogram, shown where a chat, caller, member or profile has no picture.
import SwiftUI
import UIKit

/// Up to two initials from the words of a name that start with a letter ("" when none do,
/// as for a bare phone number).
func monogramInitials(_ name: String) -> String {
    let words = name.split(whereSeparator: { $0.isWhitespace }).filter { $0.first?.isLetter == true }
    return words.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
}

// A gray dark enough at its middle for white initials to keep 3:1 (large text), darker
// still with Increase Contrast.
private func monogramStops(_ highContrast: Bool) -> (top: CGFloat, bottom: CGFloat) {
    highContrast ? (0.46, 0.36) : (0.60, 0.48)
}

/// The Contacts monogram: initials, or a person glyph when the name has no letters, on a
/// gray gradient circle. Sized by its frame; decorative (callers label the row).
struct Monogram: View {
    let name: String
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let stops = monogramStops(contrast == .increased)
        let letters = monogramInitials(name)
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(white: stops.top), Color(white: stops.bottom)],
                                             startPoint: .top, endPoint: .bottom))
                if letters.isEmpty {
                    Image(systemName: "person.fill")
                        .font(.system(size: side * 0.5))
                        .foregroundStyle(.white)
                } else {
                    Text(letters)
                        .font(.system(size: side * 0.4, weight: .medium, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

private let monogramCache = NSCache<NSString, UIImage>()

/// The monogram as an image, for UIKit cells. Cached by name, side and contrast.
@_cdecl("UMonogramImage")
public func UMonogramImage(_ name: NSString, _ side: CGFloat) -> UIImage {
    let high = UIAccessibility.isDarkerSystemColorsEnabled
    let key = "\(name)|\(side)|\(high)" as NSString
    if let hit = monogramCache.object(forKey: key) { return hit }
    let stops = monogramStops(high)
    let letters = monogramInitials(name as String)
    let size = CGSize(width: side, height: side)
    let img = UIGraphicsImageRenderer(size: size).image { ctx in
        let rect = CGRect(origin: .zero, size: size)
        UIBezierPath(ovalIn: rect).addClip()
        let colors = [UIColor(white: stops.top, alpha: 1).cgColor, UIColor(white: stops.bottom, alpha: 1).cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.cgContext.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: side), options: [])
        }
        if letters.isEmpty {
            let cfg = UIImage.SymbolConfiguration(pointSize: side * 0.5)
            if let glyph = UIImage(systemName: "person.fill", withConfiguration: cfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                glyph.draw(at: CGPoint(x: (side - glyph.size.width) / 2, y: (side - glyph.size.height) / 2))
            }
        } else {
            var font = UIFont.systemFont(ofSize: side * 0.4, weight: .medium)
            if let d = font.fontDescriptor.withDesign(.rounded) { font = UIFont(descriptor: d, size: side * 0.4) }
            let text = NSAttributedString(string: letters, attributes: [.font: font, .foregroundColor: UIColor.white])
            let ts = text.size()
            text.draw(at: CGPoint(x: (side - ts.width) / 2, y: (side - ts.height) / 2))
        }
    }
    monogramCache.setObject(img, forKey: key)
    return img
}
