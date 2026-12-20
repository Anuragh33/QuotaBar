import Foundation

struct ClaudeEnterprise: AIProvider {
  struct Page: Decodable {
    struct Member: Decodable {
      struct User: Decodable { let id: String }
      struct Chat: Decodable { let message_count: Int? }
      struct Unified: Decodable { let chat: Chat? }
      let user: User?, chat_metrics: Chat?, chat_cowork_unified_metrics: Unified?
    }
    let data: [Member], next_page: String?
  }
  var now: Date = .now
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    guard let key, !key.isEmpty, a.identity.wholeMatch(of: /user_[A-Za-z0-9_-]+/) != nil else {
      throw Failure("Enter a Claude Enterprise analytics key and a tagged user ID.")
    }
    let day = String(now.addingTimeInterval(-86400).ISO8601Format().prefix(10))
    var url = URLComponents(string: "https://api.anthropic.com/v1/organizations/analytics/users")
    url?.queryItems = [
      URLQueryItem(name: "date", value: day),
      URLQueryItem(name: "filter[]", value: "user_id:" + a.identity),
    ]
    guard let target = url?.url else { throw Failure("Invalid reporting URL.") }
    var request = URLRequest(url: target, timeoutInterval: 25)
    request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
    request.setValue(key, forHTTPHeaderField: "x-api-key")
    let page = try JSONDecoder().decode(Page.self, from: await client.send(request))
    guard page.data.count == 1, page.next_page == nil, let row = page.data.first,
      row.user?.id == a.identity
    else {
      throw Failure(
        "No unique member report for " + day + ". Verify the ID and allow for reporting delays.")
    }
    var rows = [Reading]()
    for (label, total) in [
      ("Chat messages", row.chat_metrics?.message_count),
      ("Unified chat messages", row.chat_cowork_unified_metrics?.chat?.message_count),
    ] {
      if let total, total >= 0 {
        rows.append(
          Reading(
            account: a.id, time: now, source: a.signalSource, metric: label, window: "Daily UTC",
            used: Decimal(total), reportDate: day))
      }
    }
    guard !rows.isEmpty else { throw Failure("No message counts returned.") }
    return rows
  }
}
