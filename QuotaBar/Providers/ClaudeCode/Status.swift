import Foundation

struct ClaudeStatus: Decodable {
  struct Limits: Decodable {
    struct Window: Decodable { let used_percentage: Decimal?, resets_at: Double? }
    let five_hour: Window?, seven_day: Window?, spend_limit: Window?
  }
  struct Context: Decodable { let total_input_tokens: Int?, total_output_tokens: Int? }
  let rate_limits: Limits?, context_window: Context?
  func rows(_ id: UUID, time: Date) -> [Reading] {
    var result = [Reading]()
    for (name, window) in [
      ("5 hours", rate_limits?.five_hour), ("Weekly", rate_limits?.seven_day),
      ("Gateway spend", rate_limits?.spend_limit),
    ] {
      guard let pct = window?.used_percentage, pct >= 0, pct <= 100 else { continue }
      result.append(
        Reading(
          account: id, time: time, source: "Claude Code status", metric: "Utilization %",
          window: name, used: pct, limit: 100,
          reset: window?.resets_at.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }))
    }
    for (name, value) in [
      ("Input tokens", context_window?.total_input_tokens),
      ("Output tokens", context_window?.total_output_tokens),
    ] {
      if let value, value >= 0 {
        result.append(
          Reading(
            account: id, time: time, source: "Claude Code status", metric: name,
            window: "Current context", used: Decimal(value)))
      }
    }
    return result
  }
}
