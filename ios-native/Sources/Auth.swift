import SwiftUI

private enum Field { case name, email, password }

struct LoginView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) var theme
    @FocusState private var focus: Field?
    @Namespace private var modeNS
    @State private var name = ""
    @State private var email = UserDefaults.standard.string(forKey: "cuadra.lastEmail") ?? ""
    @State private var info: String?
    @State private var password = ""
    @State private var signUpMode = false
    @State private var showPassword = false
    @State private var errorText: String?
    @State private var errorCount = 0
    @State private var busy = false
    private let onNavy = Color(hex: 0xA9BBD6)

    private var strength: Int {
        var score = 0
        if password.count >= 12 { score += 1 }
        if password.count >= 16 { score += 1 }
        if password.contains(where: \.isNumber) && password.contains(where: \.isLetter) { score += 1 }
        if password.contains(where: { !$0.isLetter && !$0.isNumber }) { score += 1 }
        return password.isEmpty ? 0 : max(1, score)
    }
    private var canSubmit: Bool { !busy && email.contains("@") && password.count >= (signUpMode ? 12 : 6) && (!signUpMode || !name.trimmingCharacters(in: .whitespaces).isEmpty) }
    private var passwordPlaceholder: String { tr(signUpMode ? "Mínimo 12 caracteres" : "Tu contraseña") }

    var body: some View {
        ZStack(alignment: .top) {
            theme.navy.ignoresSafeArea()
            LanguagePill(onDark: true).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 20).padding(.top, 8).zIndex(1)
            ScrollView {
                VStack(spacing: 0) {
                    hero
                    formCard
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .sensoryFeedback(.error, trigger: errorCount)
        .animation(.snappy(duration: 0.3), value: signUpMode)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                CuadraMark(size: 44, tile: true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("cuadra").font(.sora(size: 26, .bold)).foregroundStyle(.white)
                    Text("by Tech Connect").font(.ui(.caption)).foregroundStyle(onNavy)
                }
            }
            .stagger(0)
            Text(LocalizedStringKey(signUpMode ? "Empieza a poner\ntu dinero en orden." : "Tu dinero,\nen orden."))
                .font(.sora(size: 36, .bold)).foregroundStyle(.white).lineSpacing(2).contentTransition(.opacity).stagger(1)
            HStack(spacing: 18) {
                trust("lock.shield.fill", "Privado")
                trust("icloud.fill", "Respaldo")
                trust("wifi.slash", "Sin conexión")
            }.stagger(2)
        }
        .padding(.horizontal, 28).padding(.top, 60).padding(.bottom, 44)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func trust(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) { Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0x7DB6F7)); Text(LocalizedStringKey(text)).font(.ui(.footnote, .medium)).foregroundStyle(Color(hex: 0xE6EEFB)) }
    }

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            modeSwitch
            VStack(alignment: .leading, spacing: 14) {
                if signUpMode {
                    field("Nombre", icon: "person", focused: focus == .name) {
                        TextField(tr("Tu nombre"), text: $name)
                            .textContentType(.name).textInputAutocapitalization(.words)
                            .submitLabel(.next).focused($focus, equals: .name)
                            .onSubmit { focus = .email }
                    }.transition(.opacity.combined(with: .move(edge: .top)))
                }
                field("Correo electrónico", icon: "envelope", focused: focus == .email) {
                    TextField(tr("tu@correo.com"), text: $email)
                        .foregroundStyle(theme.ink)
                        .keyboardType(.emailAddress).textContentType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.next).focused($focus, equals: .email)
                        .onSubmit { focus = .password }
                }
                field("Contraseña", icon: "lock", focused: focus == .password) {
                    HStack {
                        Group {
                            if showPassword { TextField(passwordPlaceholder, text: $password) } else { SecureField(passwordPlaceholder, text: $password) }
                        }
                        .textContentType(signUpMode ? .newPassword : .password)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.go).focused($focus, equals: .password)
                        .onSubmit { if canSubmit { Task { await submit() } } }
                        Button { showPassword.toggle() } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye").foregroundStyle(theme.muted).frame(width: 44, height: 44)
                        }.accessibilityLabel(showPassword ? "Ocultar contraseña" : "Mostrar contraseña")
                    }
                }
                if signUpMode {
                    strengthMeter.transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    Button("¿Olvidaste tu contraseña?") { Task { await recover() } }
                        .font(.ui(.footnote, .semibold)).foregroundStyle(theme.accent).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            if let errorText {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Color(hex: 0xD64545))
                    Text(tr(errorText)).font(.ui(.footnote)).foregroundStyle(theme.ink)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: 0xD64545).opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 12))
                .modifier(Shake(animatableData: CGFloat(errorCount)))
                .transition(.opacity)
            }
            if let info {
                Label { Text(tr(info)).font(.ui(.footnote)).foregroundStyle(theme.ink) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x2F9E6E)) }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: 0x2F9E6E).opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Button { Task { await submit() } } label: {
                ZStack {
                    Text(LocalizedStringKey(signUpMode ? "Crear cuenta" : "Iniciar sesión")).font(.ui(.body, .semibold)).opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(.white) }
                }
                .frame(maxWidth: .infinity).frame(height: 54)
                .foregroundStyle(.white)
                .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), tint: canSubmit || busy ? theme.accent : theme.accent.opacity(0.35), interactive: true)
            }
            .buttonStyle(Pressable(scale: 0.97)).disabled(!canSubmit)
            HStack { Rectangle().fill(theme.line).frame(height: 1); Text("o").font(.ui(.footnote)).foregroundStyle(theme.muted); Rectangle().fill(theme.line).frame(height: 1) }
            Button {
                store.enterDemo()
                Diagnostics.shared.record("demo")
                Task { await store.load() }
            } label: {
                Label("Explorar la demostración", systemImage: "play.circle")
                    .font(.ui(.body, .semibold)).foregroundStyle(theme.accent)
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: true)
            }.buttonStyle(.plain)
            if store.isLocal {
                Button { store.wantsSignIn = false } label: {
                    Label("Volver a mis datos en este iPhone", systemImage: "chevron.left")
                        .font(.ui(.body, .semibold)).foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: true)
                }.buttonStyle(.plain)
            } else {
                Button { store.enterLocal() } label: {
                    Label("Usar sin cuenta", systemImage: "iphone")
                        .font(.ui(.body, .semibold)).foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: true)
                }.buttonStyle(.plain)
                Text("Tus datos se guardan solo en este iPhone. Puedes crear una cuenta después y subirlos.").font(.ui(.caption)).foregroundStyle(theme.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            HStack(spacing: 8) {
                Image("TechConnectMark").resizable().scaledToFit().frame(width: 18, height: 18)
                Text("Cuadra by Tech Connect").font(.ui(.caption)).foregroundStyle(theme.muted)
            }.frame(maxWidth: .infinity).padding(.top, 6)
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 40)
        .frame(maxWidth: .infinity, minHeight: 560, alignment: .top)
        .background(theme.paper.clipShape(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30)).ignoresSafeArea(edges: .bottom))
        .animation(.snappy(duration: 0.25), value: errorText)
    }

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { mode in
                Button { signUpMode = mode; errorText = nil; info = nil } label: {
                    Text(LocalizedStringKey(mode ? "Crear cuenta" : "Iniciar sesión")).font(.ui(.subheadline, .semibold))
                        .foregroundStyle(signUpMode == mode ? theme.ink : theme.muted)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background {
                            if signUpMode == mode {
                                RoundedRectangle(cornerRadius: 11).fill(theme.surface).shadow(color: .black.opacity(0.08), radius: 3, y: 1).matchedGeometryEffect(id: "mode", in: modeNS)
                            }
                        }
                }.buttonStyle(.plain)
            }
        }
        .padding(4).background(theme.line.opacity(0.6)).clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func field<Content: View>(_ title: String, icon: String, focused: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(title)).font(.ui(.caption, .semibold)).foregroundStyle(focused ? theme.accent : theme.muted)
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(focused ? theme.accent : theme.muted).frame(width: 20)
                content().font(.ui(.body))
            }
            .padding(.horizontal, 14).frame(minHeight: 52)
            .background(theme.surface).clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? theme.accent : theme.line, lineWidth: focused ? 2 : 1))
            .animation(.easeOut(duration: 0.15), value: focused)
        }
    }

    private var strengthMeter: some View {
        let labels = ["", "Débil", "Aceptable", "Buena", "Excelente"]
        let colors: [Color] = [theme.line, Color(hex: 0xD64545), theme.orange, Color(hex: 0x3B8EDB), Color(hex: 0x2F9E6E)]
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                ForEach(1...4, id: \.self) { step in
                    Capsule().fill(step <= strength ? colors[strength] : theme.line).frame(height: 4)
                }
            }
            (password.count < 12 ? Text("Mínimo 12 caracteres (\(password.count)/12)") : Text(LocalizedStringKey(labels[strength]))).font(.ui(.caption)).foregroundStyle(theme.muted)
        }.animation(.snappy(duration: 0.25), value: strength)
    }

    private func submit() async {
        focus = nil
        busy = true; errorText = nil; defer { busy = false }
        do {
            let address = email.trimmingCharacters(in: .whitespaces)
            try await store.signIn(email: address, password: password, signUp: signUpMode, name: name.trimmingCharacters(in: .whitespaces))
            UserDefaults.standard.set(address, forKey: "cuadra.lastEmail")
            Diagnostics.shared.record(signUpMode ? "sign_up" : "sign_in")
        } catch {
            let message = error.localizedDescription
            if message == tr("Revisa tu correo para confirmar tu cuenta.") {
                info = "Revisa tu correo para confirmar tu cuenta."; signUpMode = false
            } else {
                if message.localizedCaseInsensitiveContains("invalid login") { errorText = "Correo o contraseña incorrectos." }
                else if message.localizedCaseInsensitiveContains("already registered") { errorText = "Ese correo ya tiene una cuenta. Inicia sesión." }
                else { errorText = message }
                withAnimation(.linear(duration: 0.4)) { errorCount += 1 }
            }
        }
    }

    private func recover() async {
        let address = email.trimmingCharacters(in: .whitespaces)
        guard address.contains("@") else {
            errorText = "Escribe tu correo para enviarte el enlace."
            withAnimation(.linear(duration: 0.4)) { errorCount += 1 }
            return
        }
        busy = true; errorText = nil; info = nil; defer { busy = false }
        do { try await store.client.recover(email: address); info = "Te enviamos un enlace para restablecer tu contraseña." } catch { errorText = error.localizedDescription }
    }
}
