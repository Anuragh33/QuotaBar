import Foundation

/// One local mailbox per account. The CLI has no database or Keychain access through this path.
struct Capture: AIProvider {
  static func file(_ id: UUID) -> URL {
    URL.applicationSupportDirectory.appending(path: "QuotaBar/Signals/" + id.uuidString + ".json")
  }
  static func configure(_ a: Account) throws {
    let target = file(a.id)
    guard a.isHook && a.automatic && a.enabled else {
      if FileManager.default.fileExists(atPath: target.path) {
        try FileManager.default.removeItem(at: target)
      }
      return
    }
    try FileManager.default.createDirectory(
      at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    if !FileManager.default.fileExists(atPath: target.path) {
      try Data("[]".utf8).write(to: target, options: .atomic)
    }
  }
  static func parse(_ bytes: Data, id: UUID, gemini: Bool, time: Date) throws -> [Reading] {
    let decoder = JSONDecoder()
    return try gemini
      ? decoder.decode(GeminiEvent.self, from: bytes).rows(id, time: time)
      : decoder.decode(ClaudeStatus.self, from: bytes).rows(id, time: time)
  }
  static func run(_ args: [String]) {
    let gemini = args[1] == "--gemini-after-model"
    if gemini { print("{}") }
    guard args.count == 3, let id = UUID(uuidString: args[2]) else { return }
    let target = file(id)
    guard FileManager.default.fileExists(atPath: target.path) else { return }
    do {
      var input = Data()
      while input.count <= 16_000_000 {
        guard let chunk = try FileHandle.standardInput.read(upToCount: 65536), !chunk.isEmpty else {
          break
        }
        input.append(chunk)
      }
      guard input.count <= 16_000_000 else { return }
      let rows = try parse(input, id: id, gemini: gemini, time: .now)
      guard !rows.isEmpty else { return }
      let existing = try JSONDecoder().decode([Reading].self, from: Data(contentsOf: target))
      let combined =
        rows
        + existing.filter { old in
          !gemini && old.limit != nil && !rows.contains { $0.series == old.series }
        }
      if !gemini {
        print(
          rows.compactMap { row in
            row.validPercent.map { row.window + " " + String(Int($0)) + "% left" }
          }.joined(separator: " · "))
      }
      if FileManager.default.fileExists(atPath: target.path) {
        try JSONEncoder().encode(combined).write(to: target, options: .atomic)
      }
    } catch { return }
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let url = Self.file(a.id)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw Failure("Save the hook configuration first.")
    }
    let rows = try JSONDecoder().decode([Reading].self, from: Data(contentsOf: url))
    return rows.filter { $0.account == a.id && $0.source == a.signalSource }
  }
  static func configuration(_ a: Account) -> String {
    let path = (Bundle.main.executableURL?.path ?? "").replacingOccurrences(of: "'", with: "'\\''")
    let gemini = a.product == "Gemini CLI"
    let command =
      "'" + path + "' " + (gemini ? "--gemini-after-model" : "--claude-status") + " "
      + a.id.uuidString
    let hook = ["type": "command", "command": command]
    let object: [String: Any] =
      gemini ? ["hooks": ["AfterModel": [["hooks": [hook]]]]] : ["statusLine": hook]
    return
      (try? JSONSerialization.data(
        withJSONObject: object, options: [.prettyPrinted, .withoutEscapingSlashes])).map {
        String(decoding: $0, as: UTF8.self)
      } ?? ""
  }
}
