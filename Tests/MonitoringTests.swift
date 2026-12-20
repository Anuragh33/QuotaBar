import Foundation
import Testing

@testable import QuotaBar

struct MonitoringTests {
  @Test func awsScopes() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let bin = dir.appending(path: "mock")
    let script = """
      #!/bin/sh
      if [ "$1" = sts ]; then echo '{"Account":"123456789012"}';exit;fi
      [ "$1" = cloudwatch ] && [ "$4" = AWS/Bedrock ] && [ "$8" = "Name=ModelId,Value=model.v1" ] || exit 1
      echo "{\\"Label\\":\\"$6\\",\\"Datapoints\\":[{\\"Timestamp\\":\\"$(date -u +%Y-%m-%d)T00:00:00+00:00\\",\\"Sum\\":36}]}"
      """
    try script.write(to: bin, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bin.path)
    let provider = BedrockUsage(executable: bin)
    var profile = Account(
      product: "AWS Bedrock", name: "Fixture", identity: "123456789012", automatic: true,
      awsProfile: "work", awsRegion: "us-east-1", awsModel: "model.v1")
    let rows = try await provider.fetch(profile, key: nil, using: Fixture())
    #expect(rows.count == 3)
    #expect(rows.allSatisfy { $0.used == 36 && $0.model == "model.v1" })
    profile.identity = "000000000000"
    let other = profile
    await #expect(throws: Failure.self) {
      try await provider.fetch(other, key: nil, using: Fixture())
    }
    profile.awsProfile = "--other"
    #expect(throws: Failure.self) { try BedrockUsage.validate(profile) }
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_OPENCODE"] != nil))
  func installedOpenCode() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["QB_OPENCODE"])
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let provider = OpenCodeUsage(
      executable: URL(fileURLWithPath: path), environment: ["HOME": dir.path, "TMPDIR": dir.path])
    let a = Account(product: "OpenCode", name: "Fixture", automatic: true)
    let rows = try await provider.fetch(a, key: nil, using: Fixture())
    #expect(rows.count == 8)
    #expect(rows.allSatisfy { $0.used == 0 && $0.account == a.id })
  }
  @Test func notifications() throws {
    let suite = UUID().uuidString
    let preferences = try #require(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    preferences.set(true, forKey: "alerts")
    preferences.set(true, forKey: "dailySummary")
    preferences.set(true, forKey: "weeklySummary")
    preferences.set(true, forKey: "quiet")
    let policy = AlertPolicy(preferences: preferences, calendar: Trends.utc)
    let date = try Date("2026-12-21T09:00:00Z", strategy: .iso8601)
    let a = Account(name: "A", lowUSD: 5, spendUSD: 20)
    #expect(policy.eligible(a, at: date))
    #expect(!policy.eligible(a, at: date.addingTimeInterval(-36000)))
    #expect(policy.summaries(at: date) == ["Daily", "Weekly"])
    preferences.set(date.timeIntervalSince1970, forKey: "sentDaily")
    #expect(policy.summaries(at: date) == ["Weekly"])
    preferences.set(true, forKey: "mute.ChatGPT")
    #expect(!policy.eligible(a, at: date))
    preferences.set(false, forKey: "mute.ChatGPT")
    preferences.set(date.timeIntervalSince1970 + 30, forKey: "snoozeUntil")
    #expect(!policy.eligible(a, at: date))
    #expect(policy.eligible(a, at: date.addingTimeInterval(60)))
    var r = Reading(account: a.id, time: date, metric: "Spend USD", window: "Monthly", used: 22)
    #expect(AlertPolicy.money(a, r, now: date) != nil)
    r.metric = "Spend EUR"
    #expect(AlertPolicy.money(a, r, now: date) == nil)
    r = Reading(account: a.id, time: date, metric: "Credit USD", balance: 3)
    #expect(AlertPolicy.money(a, r, now: date) != nil)
    let full = Reading(account: a.id, time: date, used: 100, limit: 100)
    #expect(AlertPolicy.rules(a, full, now: date).first?.urgent == true)
    #expect(AlertPolicy.rules(a, full, now: date.addingTimeInterval(86401)).isEmpty)
  }
}
