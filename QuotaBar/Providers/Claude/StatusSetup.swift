import Foundation

/// Only changes the exact command owned by the selected account.
enum StatusSetup {
  static func update(_ file: URL, account: Account, install: Bool) throws {
    guard account.isHook,
      file.lastPathComponent == "settings.json", file.isFileURL
    else { throw Failure("Choose the intended CLI configuration folder.") }
    let exists = FileManager.default.fileExists(atPath: file.path)
    if exists {
      let metadata = try file.resourceValues(forKeys: [
        .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey,
      ])
      guard metadata.isSymbolicLink == false, metadata.isRegularFile == true,
        (metadata.fileSize ?? Int.max) < 2_000_000
      else { throw Failure("Select a regular settings.json file.") }
    }
    let original = try exists ? Data(contentsOf: file) : Data("{}".utf8)
    guard var settings = try? JSONSerialization.jsonObject(with: original) as? [String: Any],
      let snippet = try JSONSerialization.jsonObject(
        with: Data(Capture.configuration(account).utf8)) as? [String: Any]
    else { throw Failure("Expected a valid settings.json object.") }
    if account.product == "Gemini CLI" {
      try updateGemini(&settings, snippet: snippet, install: install)
    } else {
      guard let owned = snippet["statusLine"] as? [String: String] else {
        throw Failure("Invalid status command.")
      }
      if let current = settings["statusLine"] {
        guard (current as? [String: String]) == owned else {
          throw Failure(
            "A different status line is configured. It was left unchanged. Use Copy setup JSON for a custom wrapper."
          )
        }
        if install { return }
      } else if !install {
        throw Failure("This profile has no matching QuotaBar command.")
      }
      settings["statusLine"] = install ? owned : nil
    }
    let updated = try JSONSerialization.data(
      withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    if exists {
      guard try Data(contentsOf: file) == original else {
        throw Failure("Settings changed during setup. Try again.")
      }
      try updated.write(to: file, options: .atomic)
    } else {
      try updated.write(to: file, options: .withoutOverwriting)
    }
  }

  private static func updateGemini(
    _ settings: inout [String: Any], snippet: [String: Any], install: Bool
  ) throws {
    guard var hooks = (settings["hooks"] ?? [:]) as? [String: Any],
      var groups = (hooks["AfterModel"] ?? []) as? [[String: Any]],
      let generated = snippet["hooks"] as? [String: Any],
      let entries = generated["AfterModel"] as? [[String: Any]], let entry = entries.first,
      let commands = entry["hooks"] as? [[String: String]], let command = commands.first?["command"]
    else { throw Failure("Unsupported Gemini hook settings. No changes made.") }
    var found = false
    for index in groups.indices.reversed() {
      guard var list = groups[index]["hooks"] as? [[String: Any]] else {
        throw Failure("Unexpected AfterModel settings. No changes made.")
      }
      let originalCount = list.count
      for position in list.indices.reversed() {
        guard let text = list[position]["command"] as? String, text.contains("--gemini-after-model")
        else { continue }
        guard text == command else {
          throw Failure("A different QuotaBar Gemini profile is already configured here.")
        }
        found = true
        if !install { list.remove(at: position) }
      }
      if !install && list.isEmpty && originalCount > 0 {
        groups.remove(at: index)
      } else {
        groups[index]["hooks"] = list
      }
    }
    if install && !found { groups.append(entry) }
    if !install && !found { throw Failure("This profile has no matching Gemini hook.") }
    if groups.isEmpty {
      hooks.removeValue(forKey: "AfterModel")
    } else {
      hooks["AfterModel"] = groups
    }
    settings["hooks"] = hooks.isEmpty ? nil : hooks
  }
}
