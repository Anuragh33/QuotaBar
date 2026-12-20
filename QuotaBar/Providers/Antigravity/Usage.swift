import Foundation

struct Antigravity: AIProvider {
  struct Response: Decodable {
    struct Command: Decodable {
      struct Payload: Decodable {
        struct Group: Decodable {
          struct Bucket: Decodable {
            let window: String, remaining_fraction: Decimal?, reset_time: String?,
              remaining_count: Int?
          }
          let name: String, buckets: [Bucket]
        }
        let groups: [Group]
      }
      let name: String, data: Payload
    }
    let command: Command
  }
  static func parse(_ bytes: Data, id: UUID) throws -> [Reading] {
    guard let reply = try? JSONDecoder().decode(Response.self, from: bytes),
      reply.command.name == "usage"
    else { throw Failure("No Antigravity usage report. Check agy usage --json and CLI login.") }
    let date = Date.now
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var rows = [Reading]()
    for group in reply.command.data.groups {
      for bucket in group.buckets {
        let reset = bucket.reset_time.flatMap {
          iso.date(from: $0) ?? ISO8601DateFormatter().date(from: $0)
        }.flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
        var row = Reading(
          account: id, time: date, source: "Antigravity CLI", metric: group.name,
          window: bucket.window, reset: reset)
        if let value = bucket.remaining_fraction, value >= 0, value <= 1 {
          row.metric += " %"
          row.limit = 100
          row.used = (1 - value) * 100
        } else if let count = bucket.remaining_count, count >= 0 {
          row.balance = Decimal(count)
        } else {
          continue
        }
        rows.append(row)
      }
    }
    return rows
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let login = await LoginDiscovery().probe(.agy)
    try LoginDiscovery.verify(a, against: login)
    let reply = try await CLI(program: "agy", arguments: ["usage", "--json"]).output()
    guard reply.status == 0 else {
      throw Failure("Antigravity usage is unavailable for this login.")
    }
    let result = try Self.parse(reply.data, id: a.id)
    guard !result.isEmpty else {
      throw Failure("Antigravity returned no usage. Showing the last reading.")
    }
    if !login.email.isEmpty {
      let after = await LoginDiscovery().probe(.agy)
      guard after.state == .connected,
        after.email.caseInsensitiveCompare(login.email) == .orderedSame
      else { throw Failure("Antigravity login changed during refresh. Discarded the report.") }
    }
    return result
  }
}
