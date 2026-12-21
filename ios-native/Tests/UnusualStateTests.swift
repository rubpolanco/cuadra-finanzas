import Foundation
import Testing
@testable import Cuadra

@Suite struct UnusualStateTests {
    private func sample() -> UnusualState {
        var s = UnusualState()
        s.dismiss("u1"); s.silence(.duplicate, merchant: "Uber"); s.setEnabled(true, .firstLarge); s.setEnabled(false, .priceIncrease)
        s.sensitivity = .fewer; s.notify = true; s.markNotified(["u2"]); s.lastNotifiedOn = "2027-03-15"
        return s
    }

    @Test func defaultsFollowTheKindDefaults() {
        let s = UnusualState()
        #expect(s.isEmpty && !s.notify && s.sensitivity == .normal)
        #expect(s.enabled(.merchantSpike) && s.enabled(.duplicate) && !s.enabled(.firstLarge))
    }

    @Test func settingTheDefaultAgainStoresNothing() {
        var s = UnusualState()
        s.setEnabled(true, .firstLarge); #expect(s.kinds["firstLarge"] == true)
        s.setEnabled(false, .firstLarge); #expect(s.isEmpty)
    }

    @Test func jsonRoundTripAndOldFilesDecode() throws {
        let s = sample()
        #expect(try JSONDecoder().decode(UnusualState.self, from: JSONEncoder().encode(s)) == s)
        // A file with only some fields, or an unknown sensitivity, still decodes to defaults.
        let old = try JSONDecoder().decode(UnusualState.self, from: Data(#"{"dismissed":["a"],"sensitivity":"loud"}"#.utf8))
        #expect(old.dismissed == ["a"] && old.sensitivity == .normal && !old.notify)
        #expect(try JSONDecoder().decode(UnusualState.self, from: Data("{}".utf8)).isEmpty)
    }

    @Test func listsAreBoundedAndWithoutRepeats() {
        var s = UnusualState()
        for i in 0..<(UnusualState.maxList + 20) { s.dismiss("id\(i)") }
        s.dismiss("id\(UnusualState.maxList + 19)")
        #expect(s.dismissed.count == UnusualState.maxList && s.dismissed.last == "id\(UnusualState.maxList + 19)" && s.dismissed.first == "id20")
    }

    @Test func mergeUnitesListsKeepsLocalChoicesAndNeverTurnsNotificationsOn() {
        var local = UnusualState(); local.dismiss("a"); local.setEnabled(false, .duplicate)
        var other = sample(); other.setEnabled(true, .duplicate)
        local.merge(other)
        #expect(Set(local.dismissed) == ["a", "u1"] && local.silenced == ["duplicate|uber"])
        #expect(local.kinds["duplicate"] == false && local.kinds["priceIncrease"] == false)
        #expect(local.sensitivity == .fewer && !local.notify)
    }

    @Test func oldBackupsDecodeWithoutTheField() throws {
        let snap = Snapshot(transactions: [], accounts: [], debts: [], goals: [], budgets: [], transfers: [], recurring: [], rules: [], payments: nil)
        let old = try JSONEncoder().encode(Backup.make(snapshot: snap, households: [], sharedExpenses: [], base: "DOP", country: "DO", rates: [:]))
        let decoded = try #require(Backup.decode(old))
        #expect(decoded.unusual == nil)
        var withState = decoded; withState.unusual = sample()
        let back = try #require(Backup.decode(JSONEncoder().encode(withState)))
        #expect(back.unusual == sample())
    }

    @Test func fileRoundTripAndWipePaths() throws {
        let uid = "unusual-test-\(UUID().uuidString)"
        #expect(Persistence.saveUnusual(sample(), uid: uid))
        #expect(Persistence.loadUnusual(uid: uid) == sample())
        Persistence.clear(uid: uid)
        #expect(Persistence.loadUnusual(uid: uid) == nil)
        // A default state removes the file.
        #expect(Persistence.saveUnusual(sample(), uid: uid))
        #expect(Persistence.saveUnusual(UnusualState(), uid: uid))
        #expect(Persistence.loadUnusual(uid: uid) == nil)
        // An unreadable copy that load moved aside is removed too.
        let url = try #require(Persistence.fileURL("unusual-\(uid)"))
        try Data("not json".utf8).write(to: url)
        #expect(Persistence.loadUnusual(uid: uid) == nil)
        let dir = url.deletingLastPathComponent()
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("unusual-\(uid).unreadable-") })
        Persistence.removeUnreadable(uid: uid)
        #expect(try !FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("unusual-\(uid)") })
    }

    @MainActor @Test func storeKeepsChoicesPerUserAndClearsThem() {
        let store = Store()
        store.dismissUnusual("u9")
        #expect(store.unusual.dismissed == ["u9"])
    }
}
