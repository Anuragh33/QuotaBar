import Foundation

/// No shell, inherited API keys or project working directory.
struct CLI: Sendable {
  let program: String
  let arguments: [String]
  var environment: [String: String] = [:]
  var timeout: Double = 25
  var executable: URL?
  static let search = [
    "/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin", "/usr/bin", "/bin",
  ]
  static func locate(_ name: String) -> URL? {
    var locations = search
    if name == "gemini" { locations.append(CLIInstaller.prefix.appending(path: "bin").path) }
    if name == "opencode" { locations.append(NSHomeDirectory() + "/.opencode/bin") }
    return locations.map { URL(fileURLWithPath: $0).appending(path: name) }.first {
      FileManager.default.isExecutableFile(atPath: $0.path)
    }
  }
  func execute<T: Sendable>(_ handle: @escaping @Sendable (FileHandle, FileHandle) throws -> T)
    async throws -> T
  {
    try await run { input, output, _ in try handle(input, output) }
  }
  struct Output: Sendable {
    let data: Data
    let status: Int32
  }
  func output() async throws -> Output {
    try await run { input, output, process in
      try input.close()
      var bytes = Data()
      while !Task.isCancelled {
        let chunk = output.availableData
        if chunk.isEmpty { break }
        guard bytes.count + chunk.count <= 2_000_000 else {
          throw Failure("Oversize CLI response.")
        }
        bytes.append(chunk)
      }
      try Task.checkCancellation()
      process.waitUntilExit()
      guard process.terminationReason == .exit else {
        throw Failure("CLI interrupted or timed out.")
      }
      return Output(data: bytes, status: process.terminationStatus)
    }
  }
  // Keep stdin open while the CLI waits for its browser callback. Never collect login URLs.
  func browserLogin() async throws {
    try await run(discardOutput: true) { _, _, process in
      process.waitUntilExit()
      try Task.checkCancellation()
      guard process.terminationReason == .exit && process.terminationStatus == 0 else {
        throw Failure("Browser sign-in did not finish. Retry or check your current login.")
      }
    }
  }
  private func run<T: Sendable>(
    discardOutput: Bool = false,
    _ handle: @escaping @Sendable (FileHandle, FileHandle, Process) throws -> T
  ) async throws -> T {
    let process = Process()
    guard let url = executable ?? Self.locate(program) else {
      throw Failure("Install \(program) in a supported CLI location.")
    }
    process.executableURL = url
    process.arguments = arguments
    process.environment = [
      "HOME": NSHomeDirectory(), "PATH": Self.search.joined(separator: ":"), "LANG": "en_US.UTF-8",
    ].merging(environment) { _, new in new }
    process.currentDirectoryURL = URL(fileURLWithPath: "/")
    let output = Pipe()
    let input = Pipe()
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    if discardOutput {
      process.standardOutput = FileHandle.nullDevice
    } else {
      process.standardOutput = output
    }
    process.standardInput = input
    process.standardError = FileHandle.nullDevice
    try Task.checkCancellation()
    let operation = Task.detached(priority: .utility) {
      try Task.checkCancellation()
      try process.run()
      let watchdog = Task {
        try await Task.sleep(for: .seconds(timeout))
        if process.isRunning { process.terminate() }
        try await Task.sleep(for: .seconds(2))
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
      }
      defer {
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
        watchdog.cancel()
      }
      try Task.checkCancellation()
      return try handle(input.fileHandleForWriting, output.fileHandleForReading, process)
    }
    return try await withTaskCancellationHandler {
      try await operation.value
    } onCancel: {
      operation.cancel()
      if process.isRunning {
        process.terminate()
        Task.detached {
          try? await Task.sleep(for: .seconds(2))
          if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
      }
    }
  }
}
struct RPCStream {
  var buffer = Data()
  let input: FileHandle, output: FileHandle
  func send(_ json: String) throws {
    try input.write(contentsOf: Data((json + "\n").utf8))
  }
  mutating func message() throws -> [String: Any] {
    while !buffer.contains(10) {
      let chunk = output.availableData
      guard !chunk.isEmpty, buffer.count + chunk.count <= 2_000_000 else {
        throw Failure("Codex disconnected or timed out. Check the CLI installation and profile.")
      }
      buffer.append(chunk)
    }
    guard let end = buffer.firstIndex(of: 10) else { throw Failure("Incomplete Codex message.") }
    let line = Data(buffer[..<end])
    buffer.removeSubrange(...end)
    return (try? JSONSerialization.jsonObject(with: line) as? [String: Any]) ?? [:]
  }
  mutating func receive<T: Decodable>(_ type: T.Type, id: Int) throws -> T {
    for _ in 0..<128 {
      let reply = try message()
      guard reply["id"] as? Int == id
      else { continue }
      guard let result = reply["result"] as? [String: Any] else {
        if let error = reply["error"] as? [String: Any] {
          let details = error["data"] as? [String: Any]
          let status = details?["httpStatusCode"] as? Int ?? error["code"] as? Int
          if status == 401 { throw Codex.ExpiredLogin() }
          if status == 429 { throw Failure("Codex is rate limited. Retry later.", 300) }
        }
        throw Failure("Codex denied the request. Verify CLI login and usage access.", 300)
      }
      return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: result))
    }
    throw Failure("No matching Codex reply.")
  }
}
