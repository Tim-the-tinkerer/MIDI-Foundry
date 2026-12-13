#if canImport(SwiftUI)
import SwiftUI

/// Shared drawing surface and transport interaction. Workspace layers supply their own notes and colors.
public struct PianoRollSurface: View {
    private let background: Color
    private let border: Color
    private let radius: CGFloat
    private let borderWidth: CGFloat
    private let draw: (GraphicsContext, CGSize) -> Void
    private let onDrag: (CGPoint) -> Void
    private let onEnd: (CGPoint) -> Void

    public init(background: Color, border: Color, radius: CGFloat, borderWidth: CGFloat = 1,
                draw: @escaping (GraphicsContext, CGSize) -> Void,
                onDrag: @escaping (CGPoint) -> Void, onEnd: @escaping (CGPoint) -> Void = { _ in }) {
        self.background = background; self.border = border; self.radius = radius; self.borderWidth = borderWidth
        self.draw = draw; self.onDrag = onDrag; self.onEnd = onEnd
    }
    public var body: some View {
        Canvas { context, size in draw(context, size) }
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(border, lineWidth: borderWidth))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { onDrag($0.location) }
                .onEnded { onEnd($0.location) })
    }
}

extension PianoRollGeometry {
    public func drawPlayhead(_ context: GraphicsContext, size: CGSize, time: TimeInterval, color: Color, lineWidth: CGFloat) {
        let position = x(at: time, width: size.width)
        var line = Path()
        line.move(to: CGPoint(x: position, y: 2))
        line.addLine(to: CGPoint(x: position, y: size.height - 2))
        context.stroke(line, with: .color(color), lineWidth: lineWidth)
    }
}
#endif
