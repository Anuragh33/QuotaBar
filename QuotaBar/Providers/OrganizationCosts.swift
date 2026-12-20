import Foundation

extension Account {
  var costReport: Bool {
    product == "OpenAI API" || product == "Anthropic API" || product == "Together AI"
  }
}

/// Direct organization costs. Only the month-to-date total is retained.
struct OrganizationCosts: AIProvider {
  let anthropic: Bool
  var now: Date = .now
  struct Page<Bucket: Decodable>: Decodable {
    let data: [Bucket], has_more: Bool, next_page: String?
  }
  struct OpenBucket: Decodable {
    struct Item: Decodable {
      struct Amount: Decodable { let value: Decimal, currency: String }
      let amount: Amount
    }
    let start_time: Int, results: [Item]
  }
  struct ClaudeBucket: Decodable {
    struct Item: Decodable { let amount: String, currency: String }
    let starting_at: String, results: [Item]
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    guard let key, !key.isEmpty else { throw Failure("An organization admin key is required.") }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .gmt
    guard let start = cal.dateInterval(of: .month, for: now)?.start else {
      throw Failure("Unavailable reporting month.")
    }
    let endpoint =
      anthropic
      ? "https://api.anthropic.com/v1/organizations/cost_report"
      : "https://api.openai.com/v1/organization/costs"
    var page: String?
    var visited = Set<String>()
    var dates = Set<Date>()
    var total = Decimal.zero
    var count = 0
    let invalid = Failure("Invalid or incomplete organization cost report.")
    func check(_ date: Date) throws {
      guard date >= start, date <= now, dates.insert(date).inserted else { throw invalid }
    }
    for _ in 0..<32 {
      var url = URLComponents(string: endpoint)
      var items = [
        URLQueryItem(
          name: anthropic ? "starting_at" : "start_time",
          value: anthropic ? start.ISO8601Format() : String(Int(start.timeIntervalSince1970)))
      ]
      if let page { items.append(URLQueryItem(name: "page", value: page)) }
      url?.queryItems = items
      let encoded = url?.percentEncodedQuery
      url?.percentEncodedQuery = encoded?.replacingOccurrences(of: "+", with: "%2B")
      guard let target = url?.url else { throw invalid }
      var request = URLRequest(url: target, timeoutInterval: 25)
      if anthropic {
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
      } else {
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
      }
      let data = try await client.send(request)
      let more: Bool
      if anthropic {
        let reply = try JSONDecoder().decode(Page<ClaudeBucket>.self, from: data)
        for bucket in reply.data {
          guard
            let day = (try? Date(bucket.starting_at, strategy: .iso8601))
              ?? (try? Date(
                bucket.starting_at, strategy: .iso8601.time(includingFractionalSeconds: true)))
          else { throw invalid }
          try check(day)
          for item in bucket.results {
            guard item.currency.uppercased() == "USD",
              item.amount.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil,
              let cents = Decimal(string: item.amount, locale: Locale(identifier: "en_US_POSIX"))
            else { throw invalid }
            total += cents / 100
            count += 1
          }
        }
        more = reply.has_more
        page = reply.next_page
      } else {
        let reply = try JSONDecoder().decode(Page<OpenBucket>.self, from: data)
        for bucket in reply.data {
          try check(Date(timeIntervalSince1970: Double(bucket.start_time)))
          for item in bucket.results {
            guard item.amount.currency.uppercased() == "USD" else { throw invalid }
            total += item.amount.value
            count += 1
          }
        }
        more = reply.has_more
        page = reply.next_page
      }
      if !more {
        guard count > 0 else { throw Failure("No cost entries reported yet this month.") }
        return [
          Reading(
            account: a.id, time: now,
            source: anthropic ? "Anthropic Costs API" : "OpenAI Costs API", metric: "Spend USD",
            window: "Monthly", used: total)
        ]
      }
      guard let page, !page.isEmpty, visited.insert(page).inserted else { throw invalid }
    }
    throw invalid
  }
}
