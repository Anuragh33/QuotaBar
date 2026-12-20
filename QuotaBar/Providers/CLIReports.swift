import Foundation

struct OpenCodeUsage: AIProvider {
  struct Stats: Decodable {
    struct Tokens: Decodable {
      struct Cache: Decodable { let read, write: Int }
      let input, output, reasoning: Int
      let cache: Cache
    }
    struct Period: Decodable { let from, to: Double }
    let range: Period
    let tokens: Tokens
    let prompts, sessions: Int
    let cost: Decimal
  }
  var executable: URL?
  var environment = [String: String]()
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    let response = try await CLI(
      program: "opencode", arguments: ["stats", "--json", "--days", "1", "--standalone"],
      environment: environment, executable: executable
    ).output()
    guard response.status == 0 else {
      throw Failure(
        "Install OpenCode with standalone JSON stats support and check opencode stats --json --days 1 --standalone."
      )
    }
    let stats = try JSONDecoder().decode(Stats.self, from: response.data)
    let when = Date(timeIntervalSince1970: stats.range.to / 1000)
    guard abs(when.timeIntervalSinceNow) < 300,
      abs(Calendar.current.startOfDay(for: when).timeIntervalSince1970 - stats.range.from / 1000)
        < 1, stats.cost >= 0
    else { throw Failure("Unexpected OpenCode reporting period or cost.") }
    let t = stats.tokens
    let counts = [
      ("Input tokens", t.input), ("Output tokens", t.output), ("Reasoning tokens", t.reasoning),
      ("Cache read tokens", t.cache.read), ("Cache write tokens", t.cache.write),
      ("Prompts", stats.prompts), ("Sessions", stats.sessions),
    ]
    guard counts.allSatisfy({ $0.1 >= 0 }) else { throw Failure("Invalid OpenCode count.") }
    func reading(_ metric: String, _ value: Decimal) -> Reading {
      Reading(
        account: a.id, time: when, source: "OpenCode CLI", metric: metric, window: "Local day",
        used: value)
    }
    return counts.map { reading($0.0, Decimal($0.1)) } + [reading("Reported cost USD", stats.cost)]
  }
}

struct BedrockUsage: AIProvider {
  struct Identity: Decodable { let Account: String }
  struct Stats: Decodable {
    struct Point: Decodable {
      let Sum: Decimal
      let Timestamp: String
    }
    let Label: String, Datapoints: [Point]
  }
  var executable: URL?
  static func validate(_ a: Account) throws {
    guard a.identity.wholeMatch(of: /[0-9]{12}/) != nil,
      let profile = a.awsProfile,
      profile.wholeMatch(of: /[a-zA-Z0-9_][a-zA-Z0-9_@.+=-]{0,127}/) != nil,
      let region = a.awsRegion, region.wholeMatch(of: /[a-z]{2}(-[a-z0-9]+)+-[0-9]+/) != nil,
      let model = a.awsModel, model.wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9:._\/-]{0,511}/) != nil
    else {
      throw Failure(
        "Enter the AWS CLI profile, region, exact CloudWatch ModelId and 12-digit account ID.")
    }
  }
  func fetch(_ a: Account, key: String?, using client: any Transport) async throws -> [Reading] {
    try Self.validate(a)
    guard let profile = a.awsProfile, let region = a.awsRegion, let model = a.awsModel else {
      throw Failure("Missing AWS scope.")
    }
    func query<T: Decodable>(_ type: T.Type, _ args: [String]) async throws -> T {
      let result = try await CLI(
        program: "aws",
        arguments: args + [
          "--profile", profile, "--region", region, "--output", "json", "--no-cli-pager",
        ], environment: ["AWS_EC2_METADATA_DISABLED": "true", "AWS_CLI_AUTO_PROMPT": "off"],
        executable: executable
      ).output()
      guard result.status == 0 else {
        throw Failure("Check the AWS CLI v2 login, region and CloudWatch read access.", 900)
      }
      return try JSONDecoder().decode(type, from: result.data)
    }
    let who = try await query(Identity.self, ["sts", "get-caller-identity"])
    guard who.Account == a.identity else {
      throw Failure("AWS account mismatch. Check the CLI profile.", 900)
    }
    let now = Date()
    let start = Trends.utc.startOfDay(for: now)
    var rows = [Reading]()
    for (name, label) in [
      ("InputTokenCount", "Input tokens"), ("OutputTokenCount", "Output tokens"),
      ("Invocations", "Invocations"),
    ] {
      try Task.checkCancellation()
      let result = try await query(
        Stats.self,
        [
          "cloudwatch", "get-metric-statistics", "--namespace", "AWS/Bedrock", "--metric-name",
          name, "--dimensions", "Name=ModelId,Value=" + model, "--statistics", "Sum",
          "--start-time", start.ISO8601Format(), "--end-time", now.ISO8601Format(), "--period",
          "3600",
        ])
      guard result.Label == name else { throw Failure("Unexpected CloudWatch metric.") }
      if result.Datapoints.isEmpty { continue }
      var times = Set<Date>()
      var total = Decimal.zero
      for p in result.Datapoints {
        guard let date = ISO8601DateFormatter().date(from: p.Timestamp), date >= start, date <= now,
          times.insert(date).inserted, p.Sum >= 0
        else { throw Failure("Invalid or repeated CloudWatch sample.") }
        total += p.Sum
      }
      rows.append(
        Reading(
          account: a.id, time: now, source: "Bedrock CloudWatch", metric: label,
          window: "Day (UTC)", model: model, used: total))
    }
    guard !rows.isEmpty else {
      throw Failure(
        "No Bedrock samples today. Check the region and ModelId. CloudWatch data can lag.", 900)
    }
    return rows
  }
}
