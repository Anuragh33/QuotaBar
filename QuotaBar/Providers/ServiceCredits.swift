import Foundation

struct TavilyUsage: AIProvider {
  struct Response: Decodable {
    struct Key: Decodable {
      let usage: Int64
      let limit: Int64?
    }
    struct Plan: Decodable {
      let plan: String?
      let plan_usage, plan_limit: Int64
      let paygo_usage, paygo_limit: Int64?
    }
    let key: Key
    let account: Plan?
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let report = try await client.load(Response.self, "https://api.tavily.com/usage", key)
    let now = Date()
    func credits(_ metric: String, _ count: Int64, _ cap: Int64?) throws -> Reading {
      guard count >= 0, (cap ?? 0) >= 0 else { throw Failure("Unexpected Tavily credit amount.") }
      return Reading(
        account: a.id, time: now, source: "Tavily API", metric: metric, window: "Billing cycle",
        used: Decimal(count), limit: cap.flatMap { $0 > 0 ? Decimal($0) : nil },
        reportedPlan: report.account?.plan)
    }
    var rows = [try credits("Key credits", report.key.usage, report.key.limit)]
    if let plan = report.account {
      rows.append(try credits("Plan credits", plan.plan_usage, plan.plan_limit))
      if let usage = plan.paygo_usage {
        rows.append(try credits("Pay-as-you-go credits", usage, plan.paygo_limit))
      }
    }
    return rows
  }
}

struct FirecrawlUsage: AIProvider {
  struct Response: Decodable {
    struct Team: Decodable {
      let remainingCredits: Int64
      let planCredits: Int64?
      let billingPeriodEnd: String?
    }
    let success: Bool
    let data: Team?
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let report = try await client.load(
      Response.self, "https://api.firecrawl.dev/v2/team/credit-usage", key)
    guard report.success, let team = report.data, team.remainingCredits >= 0,
      (team.planCredits ?? 0) >= 0
    else { throw Failure("No valid Firecrawl team credit report.") }
    var end: Date?
    if let raw = team.billingPeriodEnd {
      let formatter = ISO8601DateFormatter()
      formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      guard let parsed = formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) else {
        throw Failure("Invalid Firecrawl billing period.")
      }
      end = parsed
    }
    // Additional team credits can exceed the base plan. Never infer spend from the difference.
    let cap = team.planCredits.flatMap { $0 > 0 && $0 >= team.remainingCredits ? Decimal($0) : nil }
    return [
      Reading(
        account: a.id, source: "Firecrawl API", metric: "Team credits", window: "Billing cycle",
        limit: cap, balance: Decimal(team.remainingCredits), reset: end)
    ]
  }
}

struct ElevenLabsUsage: AIProvider {
  struct Subscription: Decodable {
    let tier: String
    let character_count, character_limit: Int64
    let next_character_count_reset_unix: Int64?
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    guard let key, !key.isEmpty,
      let url = URL(string: "https://api.elevenlabs.io/v1/user/subscription")
    else { throw Failure("Enter an ElevenLabs key.") }
    var request = URLRequest(url: url, timeoutInterval: 20)
    request.setValue(key, forHTTPHeaderField: "xi-api-key")
    let r = try JSONDecoder().decode(Subscription.self, from: await client.send(request))
    guard r.character_count >= 0, r.character_limit >= 0, !r.tier.isEmpty else {
      throw Failure("Unexpected ElevenLabs subscription.")
    }
    let reset = try r.next_character_count_reset_unix.map { seconds in
      guard (1_000_000_000...99_999_999_999).contains(seconds) else {
        throw Failure("Invalid ElevenLabs reset date.")
      }
      return Date(timeIntervalSince1970: Double(seconds))
    }
    return [
      Reading(
        account: a.id, source: "ElevenLabs API", metric: "Characters", window: "Subscription",
        used: Decimal(r.character_count),
        limit: r.character_limit > 0 ? Decimal(r.character_limit) : nil, reset: reset,
        reportedPlan: r.tier)
    ]
  }
}
