import Foundation

private func amount(_ text: String) throws -> Decimal {
  guard text.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil,
    let result = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), !result.isNaN
  else { throw Failure("Invalid monetary value in billing report.") }
  return result
}
struct GatewayCredits: AIProvider {
  struct Report: Decodable { let balance: String, total_used: String }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    guard let key, !key.isEmpty else { throw Failure("Enter a Vercel AI Gateway key.") }
    var url = URLComponents(string: "https://ai-gateway.vercel.sh/v1/credits")
    if !a.identity.isEmpty {
      url?.queryItems = [
        URLQueryItem(name: a.identity.hasPrefix("team_") ? "teamId" : "slug", value: a.identity)
      ]
    }
    guard let path = url?.url?.absoluteString else { throw Failure("Invalid team identifier.") }
    let report = try await client.load(Report.self, path, key)
    let now = Date.now
    return [
      Reading(
        account: a.id, time: now, source: "Vercel Gateway API", metric: "Gateway credits USD",
        window: "Current", balance: try amount(report.balance)),
      Reading(
        account: a.id, time: now, source: "Vercel Gateway API", metric: "Credits consumed USD",
        window: "Total", used: try amount(report.total_used)),
    ]
  }
}

struct TogetherBilling: AIProvider {
  struct Page: Decodable {
    struct Bucket: Decodable {
      struct Line: Decodable { let cost: String }
      let start_time: String, end_time: String, line_items: [Line]
    }
    let organization_id: String, billing_period: String, currency: String, data: [Bucket]
    let next_cursor: String?
    enum CodingKeys: String, CodingKey {
      case organization_id, billing_period, currency, data, next_cursor
    }
    init(from decoder: Decoder) throws {
      let box = try decoder.container(keyedBy: CodingKeys.self)
      organization_id = try box.decode(String.self, forKey: .organization_id)
      billing_period = try box.decode(String.self, forKey: .billing_period)
      currency = try box.decode(String.self, forKey: .currency)
      data = try box.decode([Bucket].self, forKey: .data)
      next_cursor = try box.decode(String?.self, forKey: .next_cursor)
    }
  }
  var now = Date.now
  static func date(_ raw: String) -> Date? {
    (try? Date(raw, strategy: .iso8601))
      ?? (try? Date(raw, strategy: .iso8601.time(includingFractionalSeconds: true)))
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    guard let key, !key.isEmpty, !a.identity.isEmpty else {
      throw Failure("Enter the Together organization ID and organization API key.")
    }
    let month = String(now.ISO8601Format().prefix(7))
    let invalid = Failure("Incomplete or inconsistent Together billing report.")
    var total = Decimal.zero
    var count = 0
    var cursor: String?
    var visited = Set<String>()
    var windows = Set<Date>()
    for _ in 0..<32 {
      var parts = URLComponents(string: "https://api.together.ai/v1/org/billing/usage")
      var query = [
        URLQueryItem(name: "month", value: month), URLQueryItem(name: "granularity", value: "hour"),
        URLQueryItem(name: "limit", value: "100"),
      ]
      if let cursor { query.append(URLQueryItem(name: "after", value: cursor)) }
      parts?.queryItems = query
      let encoded = parts?.percentEncodedQuery
      parts?.percentEncodedQuery = encoded?.replacingOccurrences(of: "+", with: "%2B")
      guard let url = parts?.url else { throw invalid }
      let response = try await client.load(Page.self, url.absoluteString, key)
      guard response.organization_id == a.identity else {
        throw Failure("Together organization differs from the saved profile. Check the ID and key.")
      }
      guard response.billing_period == month, response.currency == "USD" else { throw invalid }
      for window in response.data {
        guard let start = Self.date(window.start_time), let end = Self.date(window.end_time),
          Trends.utc.isDate(start, equalTo: now, toGranularity: .month), end <= now,
          end.timeIntervalSince(start) == 3600, windows.insert(start).inserted
        else { throw invalid }
        for line in window.line_items {
          total += try amount(line.cost)
          count += 1
        }
      }
      guard let next = response.next_cursor else {
        guard count > 0 else { throw Failure("No completed Together charges reported this month.") }
        return [
          Reading(
            account: a.id, time: now, source: "Together Billing API", metric: "Spend USD",
            window: "Monthly", used: total)
        ]
      }
      guard !next.isEmpty, visited.insert(next).inserted else { throw invalid }
      cursor = next
    }
    throw invalid
  }
}
