import SwiftUI

/// Temporary diagnostic: renders the email field with one modifier added per row. Remove after the cause is found.
struct LoginLab: View {
    @State private var e = ""
    @FocusState private var f: Bool
    private let plainString = "tu@correo.com"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("echo=[\(e)]").font(.caption)
                row("1 plain") { TextField("tu@correo.com", text: $e) }
                row("2 +contentType") { TextField("tu@correo.com", text: $e).textContentType(.emailAddress) }
                row("3 +keyboard") { TextField("tu@correo.com", text: $e).keyboardType(.emailAddress) }
                row("4 +autocap/correct") { TextField("tu@correo.com", text: $e).textInputAutocapitalization(.never).autocorrectionDisabled() }
                row("5 +submit/focus") { TextField("tu@correo.com", text: $e).submitLabel(.next).focused($f) }
                row("6 all four") { TextField("tu@correo.com", text: $e).keyboardType(.emailAddress).textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled() }
                row("7 not in strings table") { TextField("name@example.org", text: $e) }
                row("8 String init") { TextField(plainString, text: $e) }
                row("9 secure (reference)") { SecureField("tu@correo.com", text: $e) }
                row("10 username type") { TextField("tu@correo.com", text: $e).textContentType(.username) }
            }.padding()
        }
    }
    private func row<C: View>(_ label: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            c().padding(8).overlay(RoundedRectangle(cornerRadius: 8).stroke(.gray))
        }
    }
}
