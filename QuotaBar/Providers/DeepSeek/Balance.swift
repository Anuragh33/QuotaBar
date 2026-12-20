import Foundation

struct DeepSeek: AIProvider {
  struct Response: Decodable {
    struct Item: Decodable { let currency: String, total_balance: String }
    let balance_infos: [Item]
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let data = try await client.load(Response.self, "https://api.deepseek.com/user/balance", key)
    return try data.balance_infos.map { item in
      guard
        let value = Decimal(string: item.total_balance, locale: Locale(identifier: "en_US_POSIX"))
      else { throw Failure("Unknown balance") }
      return Reading(
        account: a.id, source: "Balance API", metric: "Credit " + item.currency, window: "Current",
        balance: value)
    }
  }
}
