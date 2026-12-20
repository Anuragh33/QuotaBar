import Foundation

struct OpenRouter: AIProvider {
  struct Response: Decodable {
    struct Info: Decodable {
      let usage: Decimal, usage_daily: Decimal?, usage_weekly: Decimal?, usage_monthly: Decimal?,
        limit: Decimal?, limit_remaining: Decimal?, limit_reset: String?
    }
    let data: Info
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let d = try await client.load(Response.self, "https://openrouter.ai/api/v1/key", key).data
    var rows = [Reading]()
    if d.limit_remaining != nil {
      rows.append(
        Reading(
          account: a.id, source: "Key API", metric: "Key cap USD", window: d.limit_reset ?? "Key",
          limit: d.limit, balance: d.limit_remaining))
    }
    for (window, value) in [
      ("Monthly", d.usage_monthly), ("Weekly", d.usage_weekly), ("Daily", d.usage_daily),
      ("Lifetime", d.usage),
    ] {
      if let value {
        rows.append(
          Reading(
            account: a.id, source: "Key API", metric: "Spend USD", window: window, used: value))
      }
    }
    return rows
  }
}
