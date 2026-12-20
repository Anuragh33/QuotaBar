import Foundation

struct CodexReport: Decodable {
  struct Window: Decodable { let usedPercent: Decimal, windowDurationMins: Int?, resetsAt: Double? }
  struct Credits: Decodable { let balance: String?, unlimited: Bool? }
  struct Bucket: Decodable {
    let primary: Window?, secondary: Window?, limitId: String?, planType: String?, credits: Credits?
  }
  let rateLimits: Bucket, rateLimitsByLimitId: [String: Bucket]?
  func rows(_ id: UUID, date: Date) -> [Reading] {
    var output = [Reading]()
    let buckets =
      rateLimitsByLimitId?.isEmpty == false
      ? rateLimitsByLimitId ?? [:] : [rateLimits.limitId ?? "Codex": rateLimits]
    for (label, bucket) in buckets.sorted(by: { $0.key < $1.key }) {
      for (title, optional) in [("Primary", bucket.primary), ("Secondary", bucket.secondary)] {
        guard let window = optional, window.usedPercent >= 0 else { continue }
        let duration =
          window.windowDurationMins.map { minutes in
            switch minutes {
            case 300: return " · 5 hours"
            case 10080: return " · Weekly"
            default: return " · \(minutes) min"
            }
          } ?? ""
        output.append(
          Reading(
            account: id, time: date, source: "Codex CLI export", metric: label + " %",
            window: title + duration, used: window.usedPercent, limit: 100,
            reset: window.resetsAt.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil },
            reportedPlan: bucket.planType ?? rateLimits.planType))
      }
    }
    // A shared wallet can appear on several metered buckets.
    if let credits = rateLimits.credits ?? buckets["codex"]?.credits {
      let balance = credits.balance.flatMap { raw -> Decimal? in
        guard raw.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil else { return nil }
        return Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))
      }
      if credits.unlimited == true || balance != nil {
        output.append(
          Reading(
            account: id, time: date, source: "Codex CLI export", metric: "Codex credits",
            window: "Current", balance: credits.unlimited == true ? nil : balance,
            reportedPlan: rateLimits.planType, unlimited: credits.unlimited))
      }
    }
    return output
  }
}
