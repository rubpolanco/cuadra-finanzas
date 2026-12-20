import Foundation
import Testing
@testable import Cuadra

@Suite struct ReportPresetsTests {
    private func temp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("presets-\(UUID().uuidString).json") }
    private func preset(_ id: String, _ name: String) -> SavedReport { SavedReport(id: id, name: name, query: ReportQuery()) }

    @Test func saveAndLoadRoundTrip() {
        let url = temp()
        #expect(ReportPresets.save([preset("a", "Uno"), preset("b", "Dos")], to: url))
        #expect(ReportPresets.load(from: url).map(\.name) == ["Uno", "Dos"])
        ReportPresets.save([], to: url)
        #expect(ReportPresets.load(from: url).isEmpty)
    }

    @Test func badFileReadsAsEmpty() throws {
        let url = temp()
        try Data("not json".utf8).write(to: url)
        #expect(ReportPresets.load(from: url).isEmpty)
        #expect(ReportPresets.load(from: temp()).isEmpty)
    }

    @Test func mergeReplacesSameIdAndKeepsTheRest() {
        let url = temp()
        ReportPresets.save([preset("a", "Viejo"), preset("b", "Otro")], to: url)
        ReportPresets.merge([preset("a", "Nuevo"), preset("c", "Tres")], to: url)
        #expect(ReportPresets.load(from: url).map(\.name) == ["Nuevo", "Otro", "Tres"])
        ReportPresets.merge(nil, to: url)
        #expect(ReportPresets.load(from: url).count == 3)
    }

    @Test func oldBackupFilesStillDecode() throws {
        var backup = Backup()
        #expect(backup.reportPresets == nil)
        let plain = try JSONEncoder().encode(backup)
        #expect(Backup.decode(plain)?.reportPresets == nil)
        backup.reportPresets = [preset("a", "Uno")]
        #expect(Backup.decode(try JSONEncoder().encode(backup))?.reportPresets?.first?.name == "Uno")
    }
}
