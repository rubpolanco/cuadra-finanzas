import SwiftUI
import UIKit

extension View {
    /// Number pads have no return key, so give forms a way to close the keyboard:
    /// drag the list to hide it, or tap Listo above it.
    func dismissKeyboardOnScroll() -> some View {
        scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
    }
}
