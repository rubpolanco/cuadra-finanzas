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

/// Settings, Recibos: how many photos are kept, how much space they take, and a manual clean up by age.
struct ReceiptsStorageView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @State private var years = 3
    @State private var confirm = false
    @State private var note: String?
    @State private var showImporter = false
    @State private var packageNote: String?
    private var doomed: Int {
        Calendar.current.date(byAdding: .year, value: -years, to: Date()).map { ReceiptStore.older(than: $0, refs: store.receipts).count } ?? 0
    }
    private var title: String { years == 1 ? tr("Borrar recibos de más de 1 año") : trf("Borrar recibos de más de %lld años", years) }
    var body: some View {
        List {
            if store.receipts.isEmpty {
                EmptyState(icon: "paperclip", title: "Sin recibos", message: "Activa Guardar foto del recibo al escanear uno y aparecerá aquí.").listRowBackground(Color.clear)
            } else {
                Section {
                    LabeledContent("Recibos", value: "\(store.receipts.count)")
                    LabeledContent("Espacio usado", value: ByteCountFormatter.string(fromByteCount: Int64(ReceiptIndex.totalBytes(store.receipts)), countStyle: .file))
                } footer: { Text("Las fotos están solo en este iPhone. Nada se borra solo.") }.listRowBackground(RowGlass())
                Section {
                    Stepper(value: $years, in: 1...10) { Text(title) }
                    Button(role: .destructive) { confirm = true } label: { Text(trf("Borrar %lld recibos", doomed)).frame(minHeight: 44) }.disabled(doomed == 0)
                    if let note { Text(note).font(.ui(.footnote)).foregroundStyle(theme.muted) }
                }.listRowBackground(RowGlass())
            }
            Section {
                if let uid = store.activeUid, !store.receipts.isEmpty {
                    ShareLink(item: ReceiptPackageFile(refs: store.receipts, uid: uid, base: store.receiptsBase), preview: SharePreview("Cuadra-recibos.\(ReceiptPackage.ext)")) { Label("Exportar fotos de recibos", systemImage: "square.and.arrow.up").frame(minHeight: 44) }
                }
                Button { showImporter = true } label: { Label("Importar fotos de recibos", systemImage: "square.and.arrow.down").frame(minHeight: 44) }.disabled(store.isDemo)
                if let packageNote { Text(packageNote).font(.ui(.footnote)).foregroundStyle(theme.muted) }
            } footer: { Text("El paquete es una carpeta con las fotos. La copia en JSON no lleva fotos.") }.listRowBackground(RowGlass())
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [ReceiptPackage.type, .package, .folder]) { result in
            guard case .success(let url) = result, let uid = store.activeUid else { return }
            let base = store.receiptsBase, ids = Set(store.transactions.compactMap(\.id))
            Task {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let outcome = await Task.detached { try? ReceiptPackage.importPackage(at: url, uid: uid, base: base, txIds: ids) }.value
                store.reloadReceipts()
                packageNote = outcome.map { trf("Importados: %lld. Ya estaban: %lld. Sin movimiento: %lld.", $0.imported, $0.duplicates, $0.unlinked) } ?? tr("El archivo no es un paquete de recibos válido.")
            }
        }
        .scrollContentBackground(.hidden).background(AuroraBackground())
        .navigationTitle("Recibos").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(trf("¿Borrar %lld recibos?", doomed), isPresented: $confirm, titleVisibility: .visible) {
            Button(trf("Borrar %lld recibos", doomed), role: .destructive) { note = trf("Recibos borrados: %lld", store.deleteReceipts(olderThanYears: years)) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Las fotos se borran de este iPhone. Los movimientos se quedan. No se puede deshacer.") }
    }
}
