import AppKit

/// MenuBarExtra shows only one image and one text from its label, so every
/// provider's icon and numbers are drawn into a single image.
enum StatusLabel {
    private static let iconSize: CGFloat = 14
    private static let height: CGFloat = 18
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    static func image(_ segments: [(Provider, String)]) -> NSImage {
        guard !segments.isEmpty else {
            let image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "Headroom") ?? NSImage()
            image.isTemplate = true
            return image
        }

        let iconGap: CGFloat = 4, segmentGap: CGFloat = 10
        let widths = segments.map { ceil(NSAttributedString(string: $0.1, attributes: [.font: font]).size().width) }
        let width = widths.reduce(0) { $0 + iconSize + iconGap + $1 } + segmentGap * CGFloat(segments.count - 1)

        // Drawn lazily under the menu bar's appearance, so labelColor follows
        // light and dark menu bars.
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (provider, title) in segments {
                if let icon = icon(provider) {
                    icon.draw(in: aspectFit(icon.size, in: NSRect(x: x, y: (height - iconSize) / 2, width: iconSize, height: iconSize)))
                }
                x += iconSize + iconGap
                let text = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
                let size = text.size()
                text.draw(at: NSPoint(x: x, y: (height - size.height) / 2))
                x += ceil(size.width) + segmentGap
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Fits non-square icons into the square slot without stretching them.
    private static func aspectFit(_ size: NSSize, in rect: NSRect) -> NSRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let fitted = NSSize(width: size.width * scale, height: size.height * scale)
        return NSRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2,
                      width: fitted.width, height: fitted.height)
    }

    private static var cache: [Provider: NSImage] = [:]

    static func icon(_ provider: Provider) -> NSImage? {
        if let cached = cache[provider] { return cached }
        let image = Bundle.main.url(forResource: provider.iconName, withExtension: "svg")
            .flatMap(NSImage.init(contentsOf:))
        cache[provider] = image
        return image
    }
}
