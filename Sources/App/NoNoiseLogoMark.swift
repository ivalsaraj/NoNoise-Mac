import SwiftUI
import AppKit

enum NoNoiseLogoImage {
    // Two pre-rendered static images cached once to avoid offscreen lockFocus work on
    // MenuBarExtra Scene re-evaluations. The active accent (#FFC737) MUST NOT be a
    // template image, or macOS discards its colour and re-tints it as a monochrome mask.
    private static let idleBar: NSImage = renderBar(fill: .labelColor, isTemplate: true)
    private static let activeBar: NSImage = renderBar(
        fill: NSColor(srgbRed: 1.0, green: 199.0 / 255.0, blue: 55.0 / 255.0, alpha: 1.0),
        isTemplate: false
    )

    static func menuBar(isCleaning: Bool) -> NSImage { isCleaning ? activeBar : idleBar }

    private static func renderBar(fill: NSColor, isTemplate: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)

        image.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: size).fill()

        fill.setFill()

        let bars: [(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat)] = [
            (1.5, 5.6, 2.2, 6.8),
            (5.0, 3.2, 3.0, 11.6),
            (8.2, 1.8, 2.8, 14.4),
            (11.2, 3.2, 3.0, 11.6),
            (14.3, 5.6, 2.2, 6.8)
        ]

        for bar in bars {
            let rect = NSRect(x: bar.x, y: bar.y, width: bar.width, height: bar.height)
            NSBezierPath(roundedRect: rect, xRadius: bar.width / 2, yRadius: bar.width / 2).fill()
        }

        image.unlockFocus()
        image.isTemplate = isTemplate
        return image
    }
}

struct NoNoiseLogoMark: View {
    var isActive: Bool = true

    private var centerColor: Color {
        return isActive ? Color(red: 0.94, green: 0.28, blue: 0.09) : .secondary
    }

    private var sideColor: Color {
        return isActive ? Color(red: 0.05, green: 0.25, blue: 0.16) : .secondary
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let centerWidth = width * 0.16
            let innerWidth = width * 0.18
            let outerWidth = width * 0.11

            ZStack {
                Capsule()
                    .fill(sideColor)
                    .frame(width: outerWidth, height: height * 0.38)
                    .offset(x: -width * 0.42)

                Capsule()
                    .fill(sideColor)
                    .frame(width: innerWidth, height: height * 0.66)
                    .offset(x: -width * 0.22)

                Capsule()
                    .fill(centerColor)
                    .frame(width: centerWidth, height: height * 0.82)

                Capsule()
                    .fill(sideColor)
                    .frame(width: innerWidth, height: height * 0.66)
                    .offset(x: width * 0.22)

                Capsule()
                    .fill(sideColor)
                    .frame(width: outerWidth, height: height * 0.38)
                    .offset(x: width * 0.42)
            }
            .frame(width: width, height: height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct NoNoiseLogoAsset: View {
    // Load + decode the header PNG from the bundle exactly once. Reading the file inside `body`
    // re-decoded it on every ContentView recompute (25×/sec while the popover was open, driven by
    // the telemetry storm) — see the menu-bar perf plan. `nil` when the resource is missing, which
    // falls back to the vector mark below.
    private static let cachedLogo: NSImage? = {
        guard let path = Bundle.main.path(forResource: "NoNoiseMacLogo", ofType: "png") else { return nil }
        return NSImage(contentsOfFile: path)
    }()

    var body: some View {
        Group {
            if let nsImage = Self.cachedLogo {
                Image(nsImage: nsImage)
                    .resizable()
            } else {
                NoNoiseLogoMark()
            }
        }
        .aspectRatio(contentMode: .fit)
        .accessibilityHidden(true)
    }
}
