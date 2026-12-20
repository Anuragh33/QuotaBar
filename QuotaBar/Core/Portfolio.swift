import Foundation

enum AccountState: String, CaseIterable {
  case monitoring = "Monitoring"
  case syncing = "Refreshing"
  case waiting = "Waiting for data"
  case problem = "Needs attention"
  case paused = "Paused"
  case manual = "Manual"
}
enum AccountOrder: String, CaseIterable {
  case custom = "Custom order"
  case name = "Name"
  case provider = "Provider"
  case capacity = "Lowest remaining"
  case reset = "Next reset"
  case recent = "Latest reading"
}
struct AccountFilter: Equatable {
  var query = "", product = "", group = "", model = ""
  var profile: UUID?, state: AccountState?
  var days = 0
  var pinned = false
  var near = false
  var resetSoon = false
  var order = AccountOrder.custom
  var filtering: Bool {
    var t = self
    t.order = .custom
    t.query = ""
    return t != AccountFilter()
  }
}

extension Store {
  func connection(_ a: Account) -> AccountState {
    if !a.enabled || owner(a)?.enabled == false { return .paused }
    if a.poolSource != nil, let source = owner(a) { return connection(source) }
    if !a.automatic { return .manual }
    if active.contains(a.linked ?? a.id) { return .syncing }
    if let status = status(a) { return status.hasPrefix("Waiting for ") ? .waiting : .problem }
    if current(a).isEmpty { return .waiting }
    return a.interval == 0 && a.linked == nil || owner(a)?.interval == 0 ? .manual : .monitoring
  }
  func matches(_ f: AccountFilter, now: Date = .now) -> [Account] {
    let search = f.query.trimmingCharacters(in: .whitespacesAndNewlines)
    let cutoff = now.addingTimeInterval(-Double(f.days) * 86400)
    let filtered = data.accounts.filter { a in
      guard f.profile == nil || a.id == f.profile,
        f.product.isEmpty || a.product == f.product,
        f.group.isEmpty || a.group == f.group,
        !f.pinned || a.pinned, f.state == nil || connection(a) == f.state
      else { return false }
      if f.near
        && (!a.enabled || owner(a)?.enabled == false || (primary(a)?.validPercent ?? 100) >= 25)
      {
        return false
      }
      let rows = current(a)
      if f.resetSoon
        && !rows.contains(where: {
          ($0.reset?.timeIntervalSince(now)).map { $0 > 0 && $0 <= 86400 } == true
        })
      {
        return false
      }
      if f.days > 0 || !f.model.isEmpty {
        guard
          rows.contains(where: {
            (f.model.isEmpty || $0.model == f.model) && (f.days == 0 || $0.time >= cutoff)
          })
        else { return false }
      }
      if search.isEmpty { return true }
      return
        ([a.name, a.product, a.group, a.tier, a.email, a.identity, a.metadata?.company ?? ""]
        + rows.map(\.model)).joined(separator: " ").localizedCaseInsensitiveContains(search)
    }
    if f.order == .custom { return filtered }
    return filtered.sorted { a, b in
      switch f.order {
      case .custom: return false
      case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
      case .provider: return a.product == b.product ? a.name < b.name : a.product < b.product
      case .capacity: return (primary(a)?.validPercent ?? 101) < (primary(b)?.validPercent ?? 101)
      case .reset:
        return (nextReset(a, now: now) ?? .distantFuture)
          < (nextReset(b, now: now) ?? .distantFuture)
      case .recent:
        return (current(a).map(\.time).max() ?? .distantPast)
          > (current(b).map(\.time).max() ?? .distantPast)
      }
    }
  }
  func nextReset(_ a: Account, now: Date = .now) -> Date? {
    current(a).compactMap(\.reset).filter { $0 > now }.min()
  }
  var monthlyCosts: [String: Decimal] {
    var costs = [String: Decimal]()
    for p in data.plans where !p.cancelled && p.months > 0 {
      costs[p.currency.uppercased(), default: 0] += p.monthly
    }
    return costs
  }
  func monthlyAPI(now: Date = .now) -> Decimal? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let values = data.accounts.filter {
      ($0.product == "OpenRouter" || $0.costReport) && $0.automatic
    }.compactMap {
      a in
      current(a).first {
        ["Key API", "OpenAI Costs API", "Anthropic Costs API", "Together Billing API"].contains(
          $0.source)
          && $0.metric == "Spend USD" && $0.window == "Monthly"
          && calendar.isDate($0.time, equalTo: now, toGranularity: .month)
      }?.used
    }
    return values.isEmpty ? nil : values.reduce(0, +)
  }
  func setPaused(_ account: Account, _ paused: Bool) throws {
    var copy = account
    copy.enabled = !paused
    try save(copy, key: "")
  }
  func duplicate(_ account: Account) -> Account? {
    let key = account.identity.trimmingCharacters(in: .whitespacesAndNewlines)
    return data.accounts.first { a in
      guard a.id != account.id && a.product == account.product else { return false }
      if ["Azure OpenAI", "Hugging Face"].contains(account.product), !key.isEmpty,
        key.lowercased() == a.identity.lowercased()
      {
        return true
      }
      if let member = account.billingMember, member == a.billingMember { return true }
      if account.product == "AWS Bedrock"
        && (a.awsModel != account.awsModel || a.awsRegion != account.awsRegion)
      {
        return false
      }
      if !key.isEmpty && a.identity.trimmingCharacters(in: .whitespacesAndNewlines) == key {
        return true
      }
      if account.automatic && a.automatic {
        if let org = account.boundOrganization, !org.isEmpty, org == a.boundOrganization,
          let email = account.boundEmail, !email.isEmpty,
          email.caseInsensitiveCompare(a.boundEmail ?? "") == .orderedSame
            && account.loginTool == .claude && a.loginTool == .claude
        {
          return true
        }
      }
      return false
    }
  }
}

extension Account {
  mutating func copyAppearance(from draft: Account) {
    name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
    group = draft.group
    tier = draft.tier
    plan = draft.plan
    color = draft.color
    pinned = draft.pinned
  }
}
