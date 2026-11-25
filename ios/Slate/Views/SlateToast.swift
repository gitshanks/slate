import SwiftUI
import UIKit

/// The web's toasts (`sonner`): a short line confirming what just happened,
/// or saying why it didn't, gone after four seconds. It drops in from the top,
/// clear of the controls along the bottom it would otherwise cover. Kept out
/// of `AppModel` so a toast redraws only itself.
@MainActor
@Observable
final class SlateToasts {
    static let shared = SlateToasts()

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let message: String
        let isError: Bool
    }

    private(set) var current: Toast?

    func show(_ message: String, error: Bool = false) {
        let toast = Toast(message: message, isError: error)
        withAnimation(.spring(duration: 0.35, bounce: 0.12)) { current = toast }
        UIAccessibility.post(notification: .announcement, argument: message)
        Task {
            try? await Task.sleep(for: .seconds(4))
            if current?.id == toast.id { dismiss() }
        }
    }

    func dismiss() {
        withAnimation(.easeOut(duration: 0.2)) { current = nil }
    }
}

/// Where toasts show: under the status bar, the width of a phone.
struct SlateToastLayer: View {
    private let toasts = SlateToasts.shared

    var body: some View {
        VStack {
            if let toast = toasts.current {
                HStack(spacing: 10) {
                    Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(toast.isError ? SlatePalette.danger : SlatePalette.accent)
                    Text(toast.message)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SlatePalette.text)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: 420)
                .background(SlatePalette.surface, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(SlatePalette.border, lineWidth: 1) }
                .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .id(toast.id)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onTapGesture { toasts.dismiss() }
                .accessibilityIdentifier("slate.toast")
            }
            Spacer(minLength: 0)
        }
        .allowsHitTesting(toasts.current != nil)
    }
}
