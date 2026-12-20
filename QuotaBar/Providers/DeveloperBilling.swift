import Foundation

extension Account {
  var billingMember: String? {
    automatic ? memberIdentifier : nil
  }
  var memberIdentifier: String? {
    switch product {
    case "GitHub Copilot":
      return identity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    case "Cursor": return email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    default: return nil
    }
  }
  func checkMember() throws {
    guard let member = billingMember else { return }
    if product == "Cursor" {
      let parts = member.components(separatedBy: "@")
      guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }),
        !member.contains(where: \.isWhitespace)
      else {
        throw Failure("Enter the team member’s Cursor email.")
      }
    } else if member.isEmpty || member.count > 100
      || !member.utf8.allSatisfy({
        (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
      })
    {
      throw Failure("Enter your GitHub username without @.")
    }
  }
}

struct CopilotBilling: AIProvider {
  struct Report: Decodable {
    struct Period: Decodable { let year: Int, month: Int? }
    struct Item: Decodable {
      let product, unitType: String
      let grossQuantity: Decimal
    }
    let user: String, timePeriod: Period, usageItems: [Item]
  }
  func fetch(_ account: Account, key: String?, using client: any Transport) async throws
    -> [Reading]
  {
    try account.checkMember()
    guard let key, !key.isEmpty, let member = account.billingMember else {
      throw Failure("Connect GitHub first.")
    }
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt
    let now = Date()
    let year = utc.component(.year, from: now)
    let month = utc.component(.month, from: now)
    guard
      let url = URL(
        string:
          "https://api.github.com/users/\(member)/settings/billing/ai_credit/usage?year=\(year)&month=\(month)"
      )
    else { throw Failure("Invalid username.") }
    var request = URLRequest(url: url, timeoutInterval: 20)
    request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
    let report = try JSONDecoder().decode(Report.self, from: await client.send(request))
    guard report.user.lowercased() == member, report.timePeriod.year == year,
      report.timePeriod.month == month
    else { throw Failure("GitHub returned a different member or billing period.") }
    let items = report.usageItems.filter {
      ["copilot", "copilot ai credits"].contains($0.product.lowercased())
    }
    guard !items.isEmpty,
      items.allSatisfy({
        ["credits", "ai-credits"].contains($0.unitType.lowercased()) && $0.grossQuantity >= 0
      })
    else {
      throw Failure(
        "No valid personal Copilot credit report for this month. Check your billing scope.")
    }
    return [
      Reading(
        account: account.id, time: now, source: "GitHub Billing API", metric: "Gross AI credits",
        window: "Month (UTC)", used: items.reduce(0) { $0 + $1.grossQuantity })
    ]
  }
}

struct CursorSpend: AIProvider {
  struct Report: Decodable {
    struct Member: Decodable { let email: String, spendCents: Decimal }
    let teamMemberSpend: [Member], totalPages: Int
  }
  func fetch(_ account: Account, key: String?, using client: any Transport) async throws
    -> [Reading]
  {
    try account.checkMember()
    guard let key, !key.isEmpty, let member = account.billingMember,
      let url = URL(string: "https://api.cursor.com/teams/spend")
    else { throw Failure("Connect Cursor first.") }
    var request = URLRequest(url: url, timeoutInterval: 20)
    request.httpMethod = "POST"
    request.setValue(
      "Basic " + Data((key + ":").utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "searchTerm": member, "page": 1, "pageSize": 100,
    ])
    let report = try JSONDecoder().decode(Report.self, from: await client.send(request))
    let exact = report.teamMemberSpend.filter { $0.email.lowercased() == member }
    guard report.totalPages == 1, exact.count == 1, let cents = exact.first?.spendCents, cents >= 0
    else {
      throw Failure(
        "Cursor did not return one unambiguous team member. Check the team key and email.")
    }
    return [
      Reading(
        account: account.id, source: "Cursor Admin API", metric: "Spend USD",
        window: "On demand · billing cycle", used: cents / 100)
    ]
  }
}
