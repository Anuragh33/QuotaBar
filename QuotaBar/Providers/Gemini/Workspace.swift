import Foundation

struct GeminiWorkspace: AIProvider {
  struct Page: Decodable {
    struct Item: Decodable {
      struct Event: Decodable {
        struct Parameter: Decodable { let name: String, value: String? }
        let name: String, parameters: [Parameter]?
        func value(_ field: String) -> String? { parameters?.first { $0.name == field }?.value }
      }
      let events: [Event]?
    }
    let items: [Item]?, nextPageToken: String?
  }
  var now: Date = .now
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    guard let key, let grant = try? JSONDecoder().decode(GoogleGrant.self, from: Data(key.utf8))
    else { throw Failure("Authorize Google Workspace reporting for this account.") }
    guard a.email.wholeMatch(of: /[a-zA-Z0-9._+-]+@[a-zA-Z0-9.-]+/) != nil else {
      throw Failure("Enter a Workspace member email.")
    }
    let access = try await grant.access(using: client)
    var cursor: String?
    var pages = Set<String>()
    var count = 0
    var conversations = 0
    repeat {
      var url = URLComponents(
        string: "https://admin.googleapis.com/admin/reports/v1/activity/users/" + a.email
          + "/applications/gemini_in_workspace_apps")
      var parameters = [
        "eventName": "feature_utilization",
        "startTime": now.addingTimeInterval(-86400).ISO8601Format(), "endTime": now.ISO8601Format(),
        "maxResults": "1000", "fields": "items(events(name,parameters(name,value))),nextPageToken",
      ]
      if let cursor { parameters["pageToken"] = cursor }
      url?.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
      guard let target = url?.url else { throw Failure("Invalid reporting URL.") }
      let page = try JSONDecoder().decode(Page.self, from: await client.get(target, key: access))
      for item in page.items ?? [] {
        for event in item.events ?? []
        where event.name == "feature_utilization" && event.value("app_name") == "gemini_app" {
          count += 1
          if event.value("event_category") == "active_conversations" { conversations += 1 }
        }
      }
      cursor = page.nextPageToken
      if let cursor, !pages.insert(cursor).inserted || pages.count >= 25 {
        throw Failure("The audit report is incomplete. No partial totals were saved.")
      }
      try Task.checkCancellation()
    } while cursor != nil
    return [("Gemini app events", count), ("Conversation events", conversations)].map {
      Reading(
        account: a.id, time: now, source: a.signalSource, metric: $0.0, window: "Past 24h",
        used: Decimal($0.1))
    }
  }
}
