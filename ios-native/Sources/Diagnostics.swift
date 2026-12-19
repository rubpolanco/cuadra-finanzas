import Foundation
import MetricKit
import UIKit

/// Anonymous crash and usage diagnostics. Crashes come from MetricKit (Apple delivers them on the next launch),
/// events are queued on disk and uploaded in one batch a day. Turn off in Settings.
final class Diagnostics: NSObject, MXMetricManagerSubscriber {
    static let shared = Diagnostics()
    private struct Event: Codable {
        let name: String; let props: [String: String]; let occurredAt: Date
    }
    private let queue = DispatchQueue(label: "cuadra.diagnostics")
    private var events: [Event] = []
    private let file: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("diagnostics.json")
    }()
    private let deviceId: String = {
        if let id = UserDefaults.standard.string(forKey: "cuadra.deviceId") { return id }
        let id = UUID().uuidString; UserDefaults.standard.set(id, forKey: "cuadra.deviceId"); return id
    }()
    private let sentinel = CrashSentinel()
    var enabled: Bool { UserDefaults.standard.object(forKey: "cuadra.diagnostics") as? Bool ?? true }

    func start() {
        queue.sync {
            if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Event].self, from: data) { events = saved }
        }
        MXMetricManager.shared.add(self)
        NSSetUncaughtExceptionHandler { exception in
            Diagnostics.shared.recordNow("exception", ["name": exception.name.rawValue, "reason": String((exception.reason ?? "").prefix(300)), "stack": exception.callStackSymbols.prefix(25).joined(separator: "\n")])
        }
        if sentinel.begin() {
            record("unclean_exit")
            Task { await flushIfDue(force: true) }
        }
        record("app_open")
    }

    func sessionActive(_ active: Bool) { active ? sentinel.resume() : sentinel.end() }

    /// Writes before returning, for use when the process is about to die.
    func recordNow(_ name: String, _ props: [String: String] = [:]) {
        guard enabled else { return }
        queue.sync { append(name, props) }
    }

    private func append(_ name: String, _ props: [String: String]) {
        var props = props
        if ["unclean_exit", "exception", "crash", "hang"].contains(name) { props["trail"] = events.suffix(8).map(\.name).joined(separator: ",") }
        events.append(Event(name: name, props: props, occurredAt: Date()))
        if events.count > 400 { events.removeFirst(events.count - 400) }
        if let data = try? JSONEncoder().encode(events) { try? data.write(to: file, options: .atomic) }
    }

    func record(_ name: String, _ props: [String: String] = [:]) {
        guard enabled else { return }
        queue.async { self.append(name, props) }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                let tree = String(decoding: crash.callStackTree.jsonRepresentation().prefix(12_000), as: UTF8.self)
                record("crash", ["exception": crash.exceptionType?.stringValue ?? "", "signal": crash.signal?.stringValue ?? "", "reason": crash.terminationReason ?? "", "stack": tree])
            }
            for hang in payload.hangDiagnostics ?? [] {
                record("hang", ["seconds": String(format: "%.1f", hang.hangDuration.converted(to: .seconds).value)])
            }
        }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            var props: [String: String] = [:]
            if let memory = payload.memoryMetrics { props["peak_mb"] = String(Int(memory.peakMemoryUsage.converted(to: .megabytes).value)) }
            if let exits = payload.applicationExitMetrics { props["bg_abnormal"] = String(exits.backgroundExitData.cumulativeAbnormalExitCount) }
            record("metrics", props)
        }
    }

    /// Uploads queued events at most once a day, and drops them if the server refuses them.
    func flushIfDue(force: Bool = false) async {
        guard enabled else { return }
        let last = UserDefaults.standard.double(forKey: "cuadra.diagUpload")
        guard force || Date().timeIntervalSince1970 - last > 86_400 else { return }
        let batch = queue.sync { events }
        guard !batch.isEmpty, let url = URL(string: SupabaseClient.baseURL + "/rest/v1/app_events") else { return }
        let info = Bundle.main.infoDictionary
        let device = UIDevice.current
        let rows: [[String: Any]] = batch.map { event in
            ["device_id": deviceId, "name": event.name, "props": event.props, "occurred_at": ISO8601DateFormatter().string(from: event.occurredAt),
             "app_version": info?["CFBundleShortVersionString"] as? String ?? "", "build": info?["CFBundleVersion"] as? String ?? "",
             "os": device.systemVersion, "model": device.model, "lang": AppLanguage.current.rawValue]
        }
        guard let body = try? JSONSerialization.data(withJSONObject: rows) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(SupabaseClient.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = body
        guard let (_, response) = try? await URLSession.shared.data(for: request), let code = (response as? HTTPURLResponse)?.statusCode else { return }
        if (200...299).contains(code) || (400...499).contains(code) {
            queue.async {
                self.events.removeFirst(min(batch.count, self.events.count))
                if let data = try? JSONEncoder().encode(self.events) { try? data.write(to: self.file, options: .atomic) }
            }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "cuadra.diagUpload")
        }
    }

    /// Plain JSON of what is queued, for the Settings share button.
    func exportFile() -> URL? {
        let batch = queue.sync { events }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cuadra-diagnostics.json")
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(batch) else { return nil }
        try? data.write(to: url, options: .atomic)
        return url
    }
}
