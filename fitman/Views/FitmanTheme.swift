import SwiftUI

// MARK: - Dark Form Theme
// Apply .fitmanForm() to any Form/NavigationStack that holds editable content.

extension View {
    func fitmanForm() -> some View {
        self.modifier(FitmanFormModifier())
    }
}

private struct FitmanFormModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .toolbarColorScheme(.dark)
    }
}

// MARK: - Row background used by both EditView and SettingsView

extension View {
    /// Semi-transparent white card, consistent row tint across all dark forms.
    func fitmanRow() -> some View {
        self.listRowBackground(Color.white.opacity(0.06))
            .listRowSeparatorTint(Color.white.opacity(0.08))
    }
}

// MARK: - Section header style

struct FitmanSectionHeader: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(0.35))
            .padding(.top, 4)
    }
}
