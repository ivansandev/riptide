import SharkKit
import SwiftUI

/// A top-down drawing of the R1 whose buttons can be highlighted and clicked.
struct MouseDiagram: View {
    var selection: PhysicalButton?
    var onSelect: ((PhysicalButton) -> Void)?

    @State private var hovered: PhysicalButton?

    var body: some View {
        ZStack {
            Part(path: Geometry.body)
                .fill(LinearGradient(colors: [Color(nsColor: .controlColor), Color(nsColor: .windowBackgroundColor)],
                                     startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
            Part(path: Geometry.body).stroke(.separator, lineWidth: 1)

            // Side buttons sit under the shell's edge.
            zone(.forward, Geometry.forward)
            zone(.back, Geometry.back)
            zone(.left, Geometry.left)
            zone(.right, Geometry.right)

            // Seam between the main buttons and around the palm shell.
            Part(path: Geometry.seams).stroke(.separator, style: StrokeStyle(lineWidth: 1, lineCap: .round))

            zone(.wheel, Geometry.wheel)
            zone(.dpi, Geometry.dpi)
        }
        .aspectRatio(Geometry.size.width / Geometry.size.height, contentMode: .fit)
    }

    private func zone(_ button: PhysicalButton, _ path: Path) -> some View {
        let isSelected = selection == button
        let isHovered = hovered == button && onSelect != nil
        let inset = button == .left || button == .right
        return Part(path: path)
            .fill(isSelected ? AnyShapeStyle(Color.accentColor.gradient)
                  : isHovered ? AnyShapeStyle(Color.accentColor.opacity(0.25))
                  : inset ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Color(nsColor: .tertiaryLabelColor)))
            .overlay { if !inset { Part(path: path).stroke(.separator, lineWidth: 0.5) } }
            .contentShape(Part(path: path))
            .onHover { hovered = $0 ? button : (hovered == button ? nil : hovered) }
            .onTapGesture { onSelect?(button) }
            .animation(.snappy(duration: 0.18), value: isSelected)
            .accessibilityElement()
            .accessibilityLabel(button.name)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Scales a path drawn in `Geometry.size` units to the view's bounds.
    private struct Part: Shape {
        let path: Path

        func path(in rect: CGRect) -> Path {
            path.applying(CGAffineTransform(scaleX: rect.width / Geometry.size.width,
                                            y: rect.height / Geometry.size.height))
        }
    }

    private enum Geometry {
        static let size = CGSize(width: 200, height: 340)
        static let splitY: CGFloat = 158

        static let body: Path = {
            var p = Path()
            p.move(to: CGPoint(x: 100, y: 8))
            p.addCurve(to: CGPoint(x: 174, y: 78), control1: CGPoint(x: 146, y: 8), control2: CGPoint(x: 170, y: 34))
            p.addCurve(to: CGPoint(x: 170, y: 196), control1: CGPoint(x: 178, y: 122), control2: CGPoint(x: 166, y: 156))
            p.addCurve(to: CGPoint(x: 100, y: 332), control1: CGPoint(x: 178, y: 268), control2: CGPoint(x: 158, y: 332))
            p.addCurve(to: CGPoint(x: 30, y: 196), control1: CGPoint(x: 42, y: 332), control2: CGPoint(x: 22, y: 268))
            p.addCurve(to: CGPoint(x: 26, y: 78), control1: CGPoint(x: 34, y: 156), control2: CGPoint(x: 22, y: 122))
            p.addCurve(to: CGPoint(x: 100, y: 8), control1: CGPoint(x: 30, y: 34), control2: CGPoint(x: 54, y: 8))
            p.closeSubpath()
            return p
        }()

        static let left = body.intersection(Path(CGRect(x: 0, y: 0, width: 98.5, height: splitY)))
        static let right = body.intersection(Path(CGRect(x: 101.5, y: 0, width: 100, height: splitY)))

        static let seams: Path = {
            var p = Path()
            p.move(to: CGPoint(x: 100, y: 9)); p.addLine(to: CGPoint(x: 100, y: splitY))
            p.move(to: CGPoint(x: 27, y: splitY))
            p.addQuadCurve(to: CGPoint(x: 173, y: splitY), control: CGPoint(x: 100, y: splitY + 16))
            return p
        }()

        static let wheel = Path(roundedRect: CGRect(x: 89, y: 44, width: 22, height: 58), cornerRadius: 11)
        static let dpi = Path(roundedRect: CGRect(x: 90, y: 116, width: 20, height: 24), cornerRadius: 7)
        static let forward = Path(roundedRect: CGRect(x: 14, y: 100, width: 16, height: 44), cornerRadius: 7)
        static let back = Path(roundedRect: CGRect(x: 16, y: 150, width: 16, height: 46), cornerRadius: 7)
    }
}
