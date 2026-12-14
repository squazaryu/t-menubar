import SwiftUI

enum InterfaceStyle {
    static let accent = Color(nsColor: .systemIndigo)
    static let surface = Color.primary.opacity(0.035)
}

extension View {
    func primaryMenuBarAction() -> some View {
        buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
    }

    func menuBarSearchSurface(focused: Bool) -> some View {
        padding(.horizontal, 11)
            .frame(minHeight: 34)
            .background(InterfaceStyle.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(focused ? InterfaceStyle.accent.opacity(0.65) : Color.primary.opacity(0.09))
                    .allowsHitTesting(false)
            }
    }
}
