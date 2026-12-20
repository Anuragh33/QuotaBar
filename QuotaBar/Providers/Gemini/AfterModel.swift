import Foundation

struct GeminiEvent: Decodable {
  struct Request: Decodable { let model: String? }
  struct Response: Decodable {
    struct Usage: Decodable {
      let totalTokenCount: Int?, promptTokenCount: Int?, candidatesTokenCount: Int?,
        cachedContentTokenCount: Int?, thoughtsTokenCount: Int?
    }
    let usageMetadata: Usage?
  }
  let llm_request: Request?, llm_response: Response?
  func rows(_ id: UUID, time: Date) -> [Reading] {
    guard let usage = llm_response?.usageMetadata else { return [] }
    let model = String((llm_request?.model ?? "").prefix(120))
    return [
      ("Total tokens", usage.totalTokenCount), ("Input tokens", usage.promptTokenCount),
      ("Output tokens", usage.candidatesTokenCount),
      ("Cached tokens", usage.cachedContentTokenCount),
      ("Reasoning tokens", usage.thoughtsTokenCount),
    ].compactMap { name, value in
      guard let value, value >= 0 else { return nil }
      return Reading(
        account: id, time: time, source: "Gemini CLI hook", metric: name,
        window: "Response snapshot", model: model, used: Decimal(value))
    }
  }
}
