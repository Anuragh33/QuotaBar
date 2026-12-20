import Foundation

struct Kimi: AIProvider {
  struct Response: Decodable {
    struct Info: Decodable { let available_balance: Decimal }
    let data: Info
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let data = try await client.load(
      Response.self, "https://api.moonshot.ai/v1/users/me/balance", key)
    return [
      Reading(
        account: a.id, source: "Balance API", metric: "Credit USD", window: "Current",
        balance: data.data.available_balance)
    ]
  }
}
