import Foundation
import Vision

struct Screenshot: AIProvider {
  var previous: [Reading] = []
  static let source = "Screenshot · OCR estimate"
  static func parse(_ lines: [String], account: UUID, date: Date) throws -> [Reading] {
    var result = [Reading]()
    var pending: String?
    var seen = Set<String>()
    for line in lines {
      let value = line.lowercased()
      let weekly = value.contains("weekly") || value.contains("7-day") || value.contains("7 day")
      let session =
        value.contains("5 hour") || value.contains("five hour") || value.contains("5-hour")
        || value.contains("five-hour") || value.contains("current session")
      if weekly && session { throw Failure("Ambiguous usage windows in screenshot.") }
      let label =
        weekly
        ? "Weekly" : session ? (value.contains("current session") ? "Session" : "5 hours") : nil
      let window = label ?? pending
      pending = label
      guard let window, value.contains("%") else { continue }
      pending = nil
      let matches = value.matches(
        of: /((?:[0-9]+)(?:\.[0-9]+)?)\s*%\s*(used|consumed|remaining|left)\b/)
      guard value.filter({ $0 == "%" }).count == 1, matches.count == 1, let match = matches.first,
        let amount = Decimal(string: String(match.1), locale: Locale(identifier: "en_US_POSIX")),
        amount >= 0, amount <= 100
      else { continue }
      guard seen.insert(window).inserted else {
        throw Failure("Multiple percentages for one window. Crop the image to one allowance.")
      }
      let used = match.2 == "used" || match.2 == "consumed" ? amount : 100 - amount
      result.append(
        Reading(
          account: account, time: date, source: source, metric: "Utilization %", window: window,
          used: used, limit: 100))
    }
    guard !result.isEmpty else {
      throw Failure(
        "No explicit weekly or session percentage. Include “% used” or “% remaining” in the screenshot."
      )
    }
    return result
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let root = URL(fileURLWithPath: a.endpoint)
    let keys: Set<URLResourceKey> = [
      .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
    ]
    let files = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    let candidates = try files.compactMap { url -> (URL, Date)? in
      guard ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) else { return nil }
      let attrs = try url.resourceValues(forKeys: keys)
      guard attrs.isRegularFile == true, attrs.isSymbolicLink == false,
        let time = attrs.contentModificationDate
      else { return nil }
      return (url, time)
    }
    guard let (url, date) = candidates.max(by: { $0.1 < $1.1 }) else { return [] }
    if let last = previous.first, last.account == a.id && date <= last.time { return previous }
    guard date.timeIntervalSinceNow <= 60,
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 3000,
        ] as CFDictionary)
    else { throw Failure("Invalid screenshot or file date.") }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image).perform([request])
    let lines = (request.results ?? []).compactMap { item in
      guard let top = item.topCandidates(1).first, top.confidence >= 0.75 else {
        return nil as String?
      }
      return top.string
    }
    return try Self.parse(lines, account: a.id, date: date)
  }
}
