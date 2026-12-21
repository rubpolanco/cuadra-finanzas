import SwiftUI
import UIKit

/// "Recibo de {merchant}, {date}", the spoken name of a receipt image.
func receiptLabel(_ tx: Tx) -> String { trf("Recibo de %@, %@", tx.merchant, friendlyDay(tx.occurredOn)) }

/// Small preview of a kept receipt. Blurred in private mode like amounts are.
struct ReceiptThumb: View {
    let ref: ReceiptRef
    let tx: Tx
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: "doc.text.image").font(.title2).foregroundStyle(theme.muted) }
        }
        .frame(width: 72, height: 72).background(theme.raised).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .privacy(privateMode, radius: 8)
        .accessibilityLabel(receiptLabel(tx)).accessibilityAddTraits(.isImage)
        .task(id: ref.id) {
            guard let uid = store.activeUid else { return }
            let url = ReceiptStore.thumbURL(ref, uid: uid, base: store.receiptsBase)
            image = await Task.detached { UIImage(contentsOfFile: url.path) }.value
        }
    }
}

/// The receipts of one transaction, shown in the edit sheet. Tap a thumbnail to open it full screen.
struct ReceiptSection: View {
    let tx: Tx
    @EnvironmentObject var store: Store
    @State private var viewing: ReceiptRef?
    var body: some View {
        let refs = store.receipts(for: tx)
        if !refs.isEmpty {
            Section("Recibo") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(refs) { ref in
                            Button { viewing = ref } label: { ReceiptThumb(ref: ref, tx: tx).frame(minWidth: 44, minHeight: 44) }
                                .buttonStyle(.plain).accessibilityHint(tr("Abrir a pantalla completa"))
                        }
                    }
                }
                .fullScreenCover(item: $viewing) { ref in ReceiptViewer(ref: ref, tx: tx) }
            }.listRowBackground(RowGlass())
        }
    }
}

/// Full screen receipt with pinch zoom, share and delete.
struct ReceiptViewer: View {
    let ref: ReceiptRef
    let tx: Tx
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cuadra.private") private var privateMode = false
    @State private var image: UIImage?
    @State private var missing = false
    @State private var scale: CGFloat = 1
    @State private var base: CGFloat = 1
    @State private var confirmDelete = false
    private var url: URL? { store.activeUid.map { ReceiptStore.imageURL(ref, uid: $0, base: store.receiptsBase) } }
    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().scaleEffect(scale)
                        .gesture(MagnifyGesture().onChanged { scale = min(max(base * $0.magnification, 1), 6) }.onEnded { _ in base = scale })
                        .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2.5; base = scale } }
                        .privacy(privateMode, radius: 20)
                        .accessibilityLabel(receiptLabel(tx)).accessibilityAddTraits(.isImage)
                        .accessibilityAction(named: tr("Acercar")) { withAnimation { scale = min(scale + 1, 6); base = scale } }
                        .accessibilityAction(named: tr("Alejar")) { withAnimation { scale = max(scale - 1, 1); base = scale } }
                } else if missing {
                    Text("La foto no está en este iPhone.").foregroundStyle(.white).padding()
                } else { ProgressView().tint(.white) }
            }
            .navigationTitle(tx.merchant).navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                if let url, image != nil {
                    ToolbarItem(placement: .primaryAction) { ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Compartir recibo") }
                }
                ToolbarItem(placement: .primaryAction) { Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }.accessibilityLabel("Borrar recibo") }
            }
            .confirmationDialog("¿Borrar este recibo?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Borrar recibo", role: .destructive) { store.deleteReceipt(ref); dismiss() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("La foto se borra de este iPhone. El movimiento se queda. No se puede deshacer.") }
            .task {
                guard let url else { return }
                let loaded = await Task.detached { UIImage(contentsOfFile: url.path) }.value
                if let loaded { image = loaded } else { missing = true }
            }
        }
    }
}
