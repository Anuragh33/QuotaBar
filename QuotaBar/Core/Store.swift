import Network
import SwiftUI
import UserNotifications

@Observable @MainActor final class Store {
  let logins = LoginMonitor()
  let setup = CLISetup()
  var data = Archive() {
    didSet {
      if !prepending {
        latest.removeAll(keepingCapacity: true)
        offsets = nil
      }
    }
  }
  // Offsets from the end stay valid when a new batch is prepended.
  @ObservationIgnored private var offsets: [UUID: [Int]]?
  @ObservationIgnored private var prepending = false
  private func positions(_ id: UUID, history: [Reading]) -> [Int] {
    if offsets == nil {
      var index = [UUID: [Int]]()
      for i in history.indices.reversed() {
        index[history[i].account, default: []].append(history.count - 1 - i)
      }
      offsets = index
    }
    return offsets?[id] ?? []
  }
  @ObservationIgnored var widgetReload: Task<Void, Never>?
  @ObservationIgnored var lastWidgetRefresh = Date.distantPast
  @ObservationIgnored private var latest = [UUID: (Account, [Reading])]()
  var recentConnections = [UUID]()
  var inactiveLogins = Set<UUID>()
  @ObservationIgnored var hookCutoffs = [UUID: Date]() {
    didSet {
      livePreferences?.set(
        Dictionary(uniqueKeysWithValues: hookCutoffs.map { ($0.key.uuidString, $0.value) }),
        forKey: "hookCutoffs")
    }
  }
  func markInactive(_ account: Account) {
    if inactiveLogins.insert(account.id).inserted { publishWidget() }
    if account.loginTool == .claude, hookCutoffs[account.id] != .distantFuture {
      hookCutoffs[account.id] = .distantFuture
    }
  }
  func markVerified(_ account: Account, now: Date = .now) {
    if inactiveLogins.remove(account.id) != nil { publishWidget() }
    if hookCutoffs[account.id] == .distantFuture { hookCutoffs[account.id] = now }
  }
  var errors = [UUID: String]()
  var active = Set<UUID>()
  var jobs = [UUID: Task<Void, Never>]()
  var lastSuccess = [UUID: Date]()
  var next = [UUID: Date]()
  var blocked = [UUID: Date]()
  var failures = [UUID: Int]()
  var page = "Overview"
  var message = ""
  var reviewLogins = false
  var adding = false
  var didLaunch = false
  var collapsed = Set<String>()
  var editor: Editor?
  var near: Int {
    data.accounts.filter {
      $0.enabled && $0.linked == nil && (primary($0)?.validPercent ?? 100) < 25
    }.count
  }
  var online = true
  var sleeping = false
  @ObservationIgnored private var sleepEpoch = 0
  func prepareForSleep() {
    guard !sleeping else { return }
    sleeping = true
    sleepEpoch &+= 1
    for job in jobs.values { job.cancel() }
    for waiter in capacityWaiters.values { waiter.finish() }
    capacityWaiters.removeAll(keepingCapacity: true)
    setup.interruptForSleep()
    logins.stop()
  }
  var db: DatabaseManager?
  let paged: Bool
  var historyRevision = 0
  var importing = false
  @ObservationIgnored var claimed = Set<String>()
  @ObservationIgnored var lastNotice = [UUID: Date]()
  let vault: any Vault, client: any Transport, demo: Bool
  let monitor = NWPathMonitor()
  @ObservationIgnored var signals: SourceMonitor?
  var liveUntil: Date?
  let livePreferences: UserDefaults?
  var continuous = false
  var rapidLocal = false
  var liveAccounts = Set<UUID>()
  @ObservationIgnored var rapidWorker: Task<Void, Never>?
  @ObservationIgnored var liveWorker: Task<Void, Never>?
  var worker: Task<Void, Never>?
  init(
    demo: Bool = false, vault: any Vault = Keychain(), client: any Transport = HTTP(),
    memory: Bool = false, paginate: Bool? = nil, preferences: UserDefaults? = nil
  ) {
    paged = paginate ?? !(demo || memory)
    livePreferences = demo ? nil : (preferences ?? (memory ? nil : .standard))
    rapidLocal = livePreferences?.bool(forKey: "rapidLocal") == true
    self.demo = demo
    self.vault = vault
    self.client = client
    logins.localClient = client
    do {
      let storage = try DatabaseManager(memory: demo || memory)
      install(storage, archive: try storage.load(snapshot: paged), states: try storage.states())
      if demo {
        for (name, used) in [("Personal", 74), ("Studio", 21)] {
          let a = Account(
            name: name, color: used > 50 ? "Orange" : "Indigo", tier: "Demo", pinned: true)
          data.accounts.append(a)
          for day in 0..<7 {
            data.history.append(
              Reading(
                account: a.id, time: Date.now.addingTimeInterval(Double(-day * 86400)),
                source: "Fictional", used: Decimal(used - day * 3), limit: 100,
                reset: Date.now.addingTimeInterval(7200)))
          }
        }
        try storage.save(data, append: data.history)
      }
    } catch { message = "Unable to open storage. \(error.localizedDescription)" }
  }
  private func install(_ storage: DatabaseManager, archive: Archive, states: [SyncState]) {
    data = archive
    if let saved = livePreferences?.dictionary(forKey: "hookCutoffs") as? [String: Date] {
      for profile in data.accounts where profile.loginTool == .claude {
        hookCutoffs[profile.id] = saved[profile.id.uuidString]
      }
    }
    for state in states {
      lastSuccess[state.account] = state.success
      next[state.account] = state.next
      failures[state.account] = state.failures
      blocked[state.account] = state.blocked
      errors[state.account] = state.error
    }
    db = storage
  }
  var reopening = false
  func retryStorage(file: URL = DatabaseManager.defaultFile) async {
    guard db == nil, !demo, !reopening else { return }
    reopening = true
    defer { reopening = false }
    do {
      let snapshot = paged
      let result = try await Task.detached(priority: .userInitiated) {
        let storage = try DatabaseManager.reopen(file)
        return try (storage, storage.load(snapshot: snapshot), storage.states())
      }.value
      install(result.0, archive: result.1, states: result.2)
      message = ""
      if file == DatabaseManager.defaultFile { begin() }
    } catch {
      message = "Still unable to open storage. Check file access and available disk space."
    }
  }
  var repairing = false
  var repairStatus: String?
  func repairHistory() async {
    guard !demo, !importing, active.isEmpty, let db else { return }
    importing = true
    repairing = true
    repairStatus = nil
    defer {
      importing = false
      repairing = false
    }
    do {
      let snapshot = paged
      let restored = try await Task.detached(priority: .utility) {
        try db.repairHistory()
        return try db.load(snapshot: snapshot)
      }.value
      data.history = restored.history
      historyRevision &+= 1
      publishWidget()
      repairStatus = "History checked and usage index rebuilt."
    } catch {
      repairStatus = "Couldn’t verify history. Keep your database and backups for recovery."
    }
  }
  func begin() {
    guard worker == nil, !demo, db != nil else { return }
    resumeMonitoring()
    logins.onObservation = { [weak self] prior, item in
      guard let self, self.setup.waiting != item.id else { return }
      if let a = self.observeLogin(item, previous: prior) {
        Task { await self.refresh(a.id) }
      }
    }
    if UserDefaults.standard.object(forKey: "detectLogins") as? Bool != false { checkLogins() }
    signals = SourceMonitor(self)
    signals?.update()
    monitor.pathUpdateHandler = { [weak self] path in
      let available = path.status == .satisfied
      Task { @MainActor in
        guard let self, self.online != available else { return }
        self.online = available
        if available { await self.refresh(due: true, waitForCompletion: false) }
      }
    }
    monitor.start(queue: DispatchQueue(label: "QuotaBar.network"))
    worker = Task { [weak self] in
      var maintenance = Date.distantPast
      while !Task.isCancelled, self != nil {
        if self?.sleeping == true {
          try? await Task.sleep(for: .seconds(2))
          continue
        }
        if maintenance <= .now, let self {
          maintenance = Date.now.addingTimeInterval(86400)
          self.attempt {
            try self.prune(days: UserDefaults.standard.integer(forKey: "retentionDays"))
          }
        }
        if let self,
          UserDefaults.standard.object(forKey: "detectLogins") as? Bool != false
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        {
          self.logins.scanIfDue(self.data.accounts, interval: 900)
          self.checkRecoverableLogins()
        }
        self?.signals?.update()
        await self?.refresh(due: true, waitForCompletion: false)
        self?.reminders()
        try? await Task.sleep(for: .seconds(60), tolerance: .seconds(5))
      }
    }
  }
  func owner(_ a: Account) -> Account? {
    guard let linked = a.linked else { return nil }
    return data.accounts.first {
      $0.id == linked && $0.linked == nil
        && (a.poolSource != nil || ($0.product == a.shareProduct && $0.automatic))
    }
  }
  func availableForIndicator(_ a: Account) -> Bool {
    a.enabled && owner(a)?.enabled != false && !inactiveLogins.contains(a.linked ?? a.id)
      && status(a) == nil
  }
  func status(_ a: Account) -> String? {
    if a.enabled && inactiveLogins.contains(a.linked ?? a.id) {
      return "Waiting for this login. Showing saved usage."
    }
    if a.linked != nil {
      guard let source = owner(a) else { return "Shared source disconnected. Edit this account." }
      return source.enabled ? errors[source.id] : "Shared source paused"
    }
    return errors[a.id]
  }
  // Newest first, using the same reverse offsets as current snapshots.
  func observations(_ account: Account?, during range: Range<Date>? = nil) -> [Reading] {
    if paged, let db {
      do {
        var rows = try db.readings(for: account?.id, during: range)
        if let account, let owner = owner(account) {
          rows += try db.readings(for: owner.id, during: range).filter { account.shares($0) }
          rows.sort { $0.time > $1.time }
        }
        return rows
      } catch {
        Task { @MainActor in self.message = "Unable to read the selected usage history." }
        return []
      }
    }
    let rows = data.history
    let positions = account.map { self.positions($0.id, history: rows) }
    let count = positions?.count ?? rows.count
    func index(_ n: Int) -> Int {
      guard let positions else { return n }
      return rows.count - 1 - positions[count - 1 - n]
    }
    func below(_ date: Date) -> Int {
      var lo = 0
      var hi = count
      while lo < hi {
        let mid = (lo + hi) / 2
        if rows[index(mid)].time >= date { lo = mid + 1 } else { hi = mid }
      }
      return lo
    }
    let lower = range.map { below($0.upperBound) } ?? 0
    let upper = range.map { below($0.lowerBound) } ?? count
    var result = (lower..<upper).map { rows[index($0)] }
    if let account, let source = owner(account), source.linked == nil {
      result += observations(source, during: range).filter { account.shares($0) }
      result.sort { $0.time > $1.time }
    }
    return result
  }
  func current(_ a: Account) -> [Reading] {
    if a.linked != nil {
      guard let source = owner(a) else { return [] }
      return current(source).filter { a.shares($0) }
    }
    // Observe the archive even when a cached account snapshot is still valid.
    _ = data.accounts.count
    if let cached = latest[a.id], cached.0 == a { return cached.1 }
    struct Series: Hashable {
      let metric: String, window: String, model: String
    }
    var seen = Set<Series>()
    let batch =
      a.automatic
      && (a.product == "Ollama Local" || a.screenshot || a.usesCodex || a.organizationReport
        || a.product == "Antigravity"
        || ["Tavily", "MiniMax", "Azure OpenAI"].contains(a.product) || a.product == "AWS Bedrock"
        || a.product == "OpenCode" || a.product == "OpenAI compatible"
        || a.product == "Gemini CLI")
    var date: Date?
    var result = [Reading]()
    let history = data.history
    for offset in positions(a.id, history: history).reversed() {
      let r = history[history.count - 1 - offset]
      if a.automatic {
        if a.product == "Ollama Local" {
          guard r.source == "Ollama API" else { continue }
        } else if a.keyRequired && !a.organizationReport {
          guard r.source.hasSuffix("API"), r.model.isEmpty else { continue }
        } else if r.source != a.signalSource {
          continue
        }
        if batch {
          if let date, date != r.time { break }
          date = r.time
        }
      } else if r.source.hasSuffix("API") || r.source == a.signalSource {
        continue
      }
      if seen.insert(Series(metric: r.metric, window: r.window, model: r.model)).inserted {
        result.append(r)
      }
    }
    result.sort { $0.limit != nil && $1.limit == nil }
    latest[a.id] = (a, result)
    return result
  }
  func primary(_ a: Account) -> Reading? {
    let rows = current(a)
    let now = Date.now
    var best = rows.first { ($0.reset ?? .distantFuture) > now } ?? rows.first
    var lowest = Double.infinity
    for row in rows where (row.reset ?? .distantFuture) > now {
      if let pct = row.percent, pct < lowest {
        best = row
        lowest = pct
      }
    }
    return best
  }
  var pinned: [Account] { data.accounts.filter { $0.pinned && $0.enabled } }
  func commit(_ state: Archive, append: [Reading] = [], clear: Bool = false) throws {
    guard let db else { throw Failure("Database unavailable") }
    guard !importing else { throw Failure("Wait for backup import to finish.") }
    try db.save(state, append: append, clear: clear)
    if clear {
      let retained = Set(state.accounts.map(\.id))
      inactiveLogins.formIntersection(retained)
      hookCutoffs = hookCutoffs.filter { retained.contains($0.key) }
      claimed.removeAll()
      lastNotice.removeAll()
      clearLiveAccounts()
      if state.accounts.isEmpty { setContinuous(false) }
      for job in jobs.values { job.cancel() }
      recentConnections = []
      errors = [:]
      lastSuccess = [:]
      next = [:]
      blocked = [:]
      failures = [:]
    }
    historyRevision &+= 1
    data = paged && !append.isEmpty ? try db.load(snapshot: true) : state
    if !append.isEmpty { data.history.sort { $0.time > $1.time } }
    signals?.update()
    if rapidLocal { restartRapidChecks() }
    publishWidget(force: true)
  }
  func validateProfile(_ a: Account) throws {
    try a.validateSource(in: data.accounts)
    try a.checkMember()
    guard (a.lowUSD ?? 0) >= 0, (a.spendUSD ?? 1) > 0 else {
      throw Failure("Use a nonnegative balance and a positive spending threshold.")
    }
    if ["Hugging Face", "Azure OpenAI"].contains(a.product),
      let old = data.accounts.first(where: { $0.id == a.id }),
      old.identity.lowercased() != a.identity.lowercased(),
      data.history.contains(where: {
        $0.account == a.id && ["Hugging Face API", "Azure Monitor"].contains($0.source)
      })
    {
      throw Failure("Add a new profile for a different billing scope.")
    }
    if a.product == "AWS Bedrock", let previous = data.accounts.first(where: { $0.id == a.id }),
      previous.identity != a.identity || previous.awsRegion != a.awsRegion
        || previous.awsModel != a.awsModel,
      data.history.contains(where: { $0.account == a.id && $0.source == "Bedrock CloudWatch" })
    {
      throw Failure("Add another profile for a different AWS account, region or model.")
    }
    if let old = data.accounts.first(where: { $0.id == a.id }),
      a.product == "Grok / xAI" && a.identity.lowercased() != old.identity.lowercased()
        || a.product == "OpenAI compatible" && a.endpoint != old.endpoint,
      data.history.contains(where: { $0.account == a.id && $0.source.hasSuffix("API") })
    {
      throw Failure("Use a new profile to keep this server or team's history separate.")
    }
    if let member = a.memberIdentifier, let saved = data.accounts.first(where: { $0.id == a.id }),
      saved.memberIdentifier != member
        && data.history.contains(where: { $0.account == a.id && $0.source.hasSuffix("API") })
    {
      throw Failure("Use a new profile for another billing member to keep history separate.")
    }
    if a.loginTool == .agy && a.enabled && a.boundEmail == nil {
      throw Failure("Choose Check current login before enabling automatic Antigravity tracking.")
    }
    if let saved = data.accounts.first(where: { $0.id == a.id }), let expected = saved.boundEmail,
      a.automatic, a.loginTool != nil,
      a.boundEmail?.caseInsensitiveCompare(expected) != .orderedSame
        || a.email.caseInsensitiveCompare(expected) != .orderedSame
        || a.boundOrganization != saved.boundOrganization
    {
      throw Failure(
        "Use Add another account for a different login. The original history stays separate.")
    }
    if !a.automatic && data.accounts.contains(where: { $0.linked == a.id && $0.poolSource == nil })
    {
      throw Failure("Unlink the shared allowance before disabling this source.")
    }
    guard !a.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw Failure("Enter a name.")
    }
    if let other = duplicate(a) {
      throw Failure(
        "Already connected as " + other.name + ". Edit that profile to preserve its history.")
    }
  }
  func stillMonitoring(_ snapshot: Account) -> Bool {
    guard var current = data.accounts.first(where: { $0.id == snapshot.id }) else { return false }
    if current == snapshot { return true }
    current.copyAppearance(from: snapshot)
    return current == snapshot
  }
  func updateAppearance(_ draft: Account) throws {
    guard let index = data.accounts.firstIndex(where: { $0.id == draft.id }) else {
      throw Failure("The account is no longer available.")
    }
    var state = data
    state.accounts[index].copyAppearance(from: draft)
    guard !state.accounts[index].name.isEmpty else { throw Failure("Enter an account name.") }
    try commit(state)
  }
  func togglePin(_ id: UUID) throws {
    guard var account = data.accounts.first(where: { $0.id == id }) else { return }
    account.pinned.toggle()
    try updateAppearance(account)
  }
  func moveAccount(_ id: UUID, to target: UUID) throws {
    var state = data
    guard id != target, let from = state.accounts.firstIndex(where: { $0.id == id }),
      let to = state.accounts.firstIndex(where: { $0.id == target })
    else { return }
    let account = state.accounts.remove(at: from)
    state.accounts.insert(account, at: to)
    try commit(state)
  }
  func save(_ a: Account, key: String) throws {
    guard !importing else { throw Failure("Wait for backup import to finish.") }
    try validateProfile(a)
    if a.keyRequired && !key.isEmpty {
      for other in data.accounts
      where other.id != a.id && other.product == a.product && other.keyRequired
        && !other.organizationReport && !a.organizationReport
      {
        if !["Cursor", "Hugging Face"].contains(a.product), (try? vault.read(other.id)) == key {
          throw Failure(
            "This API key already belongs to " + other.name + ". Edit that profile instead.")
        }
      }
    }
    if a.automatic && a.product == "Ollama Local" {
      let origin = try Ollama.base(a.endpoint)
      let others = data.accounts.filter { $0.id != a.id && $0.product == a.product && $0.automatic }
      if (Ollama.hasDefault([a]) && Ollama.hasDefault(others))
        || others.contains(where: { other in
          guard let server = try? Ollama.base(other.endpoint) else { return false }
          return server.scheme == origin.scheme && server.host == origin.host
            && server.port == origin.port
        })
      {
        throw Failure("This Ollama server is already monitored. Choose a different server or port.")
      }
    }
    var state = data
    let old = state.accounts.first { $0.id == a.id }
    if let i = state.accounts.firstIndex(where: { $0.id == a.id }) {
      state.accounts[i] = a
    } else {
      state.accounts.append(a)
    }
    let change = a.keyRequired || old?.keyRequired == true
    let previous = change ? try vault.read(a.id) : nil
    let value = a.keyRequired ? (key.isEmpty ? previous : key) : nil
    guard !a.keyRequired || value != nil else { throw Failure("Enter a key.") }
    if value != previous { try vault.set(value, a.id) }
    if let old, old.isHook && !a.isHook && !demo {
      var stopped = old
      stopped.enabled = false
      try Capture.configure(stopped)
    }
    if a.isHook && !demo { try Capture.configure(a) }
    do { try commit(state) } catch {
      if value != previous { try vault.set(previous, a.id) }
      throw error
    }
    if old == nil { recentConnections = [a.id] }
    if old?.loginTool != a.loginTool || old?.loginDirectory != a.loginDirectory {
      inactiveLogins.remove(a.id)
    }
    jobs[a.id]?.cancel()
    errors[a.id] = nil
    next[a.id] = nil
    if value != previous || old?.sourceMode != a.sourceMode {
      blocked[a.id] = nil
      lastSuccess[a.id] = nil
    }
    failures[a.id] = 0
    persist(a.id)
    if a.enabled && a.automatic && a.linked == nil {
      Task {
        await jobs[a.id]?.value
        await refresh(a.id)
      }
    }
  }
  func remove(_ a: Account) throws {
    guard !importing else { throw Failure("Wait for backup import to finish.") }
    var state = data
    state.accounts.removeAll { $0.id == a.id }
    state.history.removeAll { $0.account == a.id }
    jobs[a.id]?.cancel()
    if a.isHook && !demo {
      var paused = a
      paused.enabled = false
      try Capture.configure(paused)
    }
    for i in state.accounts.indices where state.accounts[i].linked == a.id {
      state.accounts[i].automatic = false
      state.accounts[i].sharedAccount = nil
      state.accounts[i].poolSource = nil
      state.accounts[i].poolModel = nil
    }
    if a.keyRequired { try vault.set(nil, a.id) }
    try commit(state)
    inactiveLogins.remove(a.id)
    hookCutoffs[a.id] = nil
    if liveAccounts.contains(a.id) { setAccountLive(a, false) }
    recentConnections.removeAll { $0 == a.id }
    next[a.id] = nil
    blocked[a.id] = nil
    lastSuccess[a.id] = nil
    failures[a.id] = nil
    errors[a.id] = nil
  }
  func record(_ rows: [Reading]) throws {
    guard !importing else { throw Failure("Wait for backup import to finish.") }
    guard let db, !rows.isEmpty else { throw Failure("No readings returned.") }
    let profiles = Dictionary(
      data.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    guard !rows.contains(where: { profiles[$0.account]?.poolSource != nil })
    else { throw Failure("Record usage on the pool source.") }
    try db.record(rows)
    historyRevision &+= 1
    if paged {
      struct Key: Hashable {
        let id: UUID
        let source, metric, window, model: String
        init(_ r: Reading) {
          id = r.account
          source = r.source
          metric = r.metric
          window = r.window
          model = r.model
        }
      }
      // The newest insertion wins ties, matching the SQL series_head upsert.
      // Only hash series belonging to accounts in this batch. Existing heads are already ordered.
      let affected = Set(rows.map(\.account))
      var changes = [Key: Reading]()
      for row in rows {
        let key = Key(row)
        if let earlier = changes[key], earlier.time > row.time { continue }
        changes[key] = row
      }
      let previous = data.history
      var removed = IndexSet()
      for id in affected {
        for offset in positions(id, history: previous) {
          let index = previous.count - 1 - offset
          let old = previous[index]
          let key = Key(old)
          guard let new = changes[key] else { continue }
          if new.time >= old.time { removed.insert(index) } else { changes[key] = nil }
        }
      }
      if !changes.isEmpty {
        let additions = rows.reversed().filter { changes[Key($0)]?.id == $0.id }.sorted {
          $0.time > $1.time
        }
        var merged = [Reading]()
        merged.reserveCapacity(previous.count - removed.count + additions.count)
        var start = 0
        for row in additions {
          while start < previous.count && previous[start].time > row.time {
            if !removed.contains(start) { merged.append(previous[start]) }
            start += 1
          }
          merged.append(row)
        }
        for span in removed.rangeView where span.upperBound > start {
          if start < span.lowerBound {
            merged.append(contentsOf: previous[start..<span.lowerBound])
          }
          start = span.upperBound
        }
        merged.append(contentsOf: previous[start...])
        prepending = true
        data.history = merged
        prepending = false
        offsets = nil
        for id in affected { latest[id] = nil }
      }
    } else {
      let ordered = rows.sorted { $0.time > $1.time }
      let count = data.history.count
      if let oldest = ordered.last, oldest.time >= (data.history.first?.time ?? .distantPast) {
        prepending = true
        data.history.insert(contentsOf: ordered, at: 0)
        prepending = false
        for (position, row) in ordered.reversed().enumerated() {
          latest.removeValue(forKey: row.account)
          offsets?[row.account, default: []].append(count + position)
        }
      } else {
        data.history.append(contentsOf: ordered)
        data.history.sort { $0.time > $1.time }
      }
    }
    publishWidget()
    for r in rows {
      if let a = profiles[r.account] { evaluate(a, r) }
    }
  }
  func reminders() {
    guard !importing else { return }
    sendSummaries()
    for a in data.accounts where allows(a) && a.linked == nil {
      if !inactiveLogins.contains(a.id), (failures[a.id] ?? 0) >= 3 {
        notify(
          a, "failed-" + Date.now.formatted(date: .numeric, time: .omitted),
          "Repeated synchronization failures")
      }
      for r in current(a) where !inactiveLogins.contains(a.id) {
        evaluate(a, r)
        if let reset = r.reset, reset <= Date.now, reset.timeIntervalSinceNow > -86400 {
          notify(a, r.series + reset.description, "Scheduled reset · " + r.series)
        }
      }
    }
  }
  @ObservationIgnored private var capacityWaiters = [UUID: AsyncStream<Void>.Continuation]()
  private func allowsLoginRefresh(_ a: Account, scheduled: Bool, verified: Bool) -> Bool {
    guard let tool = a.loginTool else { return true }
    if !verified && setup.waiting == tool.rawValue + "|" + a.loginDirectory { return false }
    if scheduled && worker != nil && inactiveLogins.contains(a.id)
      && UserDefaults.standard.object(forKey: "detectLogins") as? Bool != false
      && !ProcessInfo.processInfo.isLowPowerModeEnabled
    {
      return false
    }
    return true
  }
  func refresh(
    _ only: UUID? = nil, due: Bool = false, loopbackOnly: Bool = false, liveOnly: Bool = false,
    waitForCompletion: Bool = true, verifiedLogin: Bool = false
  ) async {
    guard !demo, !importing, !sleeping else { return }
    let epoch = sleepEpoch
    let target = data.accounts.first { $0.id == only }?.linked ?? only
    var pending = [Task<Void, Never>]()
    for a in data.accounts
    where a.automatic && a.enabled && a.linked == nil && (!loopbackOnly || a.loopbackServer)
      && (target == nil || target == a.id)
    {
      if Task.isCancelled || epoch != sleepEpoch { return }
      if liveOnly && !isLive(a) { continue }
      guard allowsLoginRefresh(a, scheduled: due, verified: verifiedLogin) else { continue }
      if !online && !a.local { continue }
      // A new login can arrive while the previous identity's job is unwinding.
      if let stale = jobs[a.id], stale.isCancelled {
        await stale.value
        guard !Task.isCancelled, epoch == sleepEpoch, !importing else { return }
      }
      if let job = jobs[a.id] {
        if waitForCompletion { pending.append(job) }
        continue
      }
      if (blocked[a.id] ?? .distantPast) > .now { continue }
      if due && !dueForCheck(a) { continue }
      while active.count >= 5 {
        let token = UUID()
        let (stream, signal) = AsyncStream<Void>.makeStream()
        capacityWaiters[token] = signal
        for await _ in stream { break }
        capacityWaiters[token] = nil
        if Task.isCancelled || epoch != sleepEpoch || importing { return }
        if jobs[a.id] != nil { break }
      }
      if let job = jobs[a.id] {
        if waitForCompletion { pending.append(job) }
        continue
      }
      guard allowsLoginRefresh(a, scheduled: due, verified: verifiedLogin) else { continue }
      guard !importing, !active.contains(a.id), stillMonitoring(a), online || a.local,
        !liveOnly || isLive(a),
        (blocked[a.id] ?? .distantPast) <= .now,
        !due || dueForCheck(a)
      else { continue }
      active.insert(a.id)
      let job = Task { await run(a, scheduled: due) }
      jobs[a.id] = job
      if waitForCompletion { pending.append(job) }
    }
    if waitForCompletion { for job in pending { await job.value } }
  }
  private func persist(_ id: UUID) {
    do {
      try db?.setState(
        SyncState(
          account: id, success: lastSuccess[id], next: next[id], blocked: blocked[id],
          error: errors[id], failures: failures[id] ?? 0))
    } catch { message = "Could not persist the last sync status." }
  }
  private func run(_ a: Account, scheduled: Bool) async {
    let hadError = errors[a.id] != nil
    defer {
      if !Task.isCancelled && stillMonitoring(a) {
        persist(a.id)
        if hadError != (errors[a.id] != nil) { publishWidget() }
      }
      active.remove(a.id)
      jobs[a.id] = nil
      for waiter in capacityWaiters.values { waiter.finish() }
      capacityWaiters.removeAll(keepingCapacity: true)
    }
    guard !Task.isCancelled, !sleeping else { return }
    do {
      var registry = ProviderRegistry()
      if a.screenshot { registry.entries[a.product] = Screenshot(previous: current(a)) }
      var rows = try await registry.refresh(a, vault: vault, client: client)
      try Task.checkCancellation()
      if a.isHook && a.loginTool == .claude
        && (a.boundEmail != nil || a.boundOrganization != nil || !a.email.isEmpty)
      {
        let login = await setup.verifyLogin(
          LoginCandidate(tool: .claude, directory: a.loginDirectory, state: .unknown))
        do { try LoginDiscovery.verify(a, against: login) } catch {
          if !Task.isCancelled && stillMonitoring(a) { markInactive(a) }
          throw error
        }
      }
      guard !Task.isCancelled, stillMonitoring(a) else { return }
      markVerified(a)
      if a.isHook || a.screenshot {
        if let cutoff = hookCutoffs[a.id] { rows.removeAll { $0.time < cutoff } }
        if rows.isEmpty {
          errors[a.id] =
            a.isHook
            ? "Waiting for fresh CLI activity."
            : "Waiting for a usage screenshot."
          next[a.id] = Date.now.addingTimeInterval(55)
          return
        }
        let existing = current(a)
        rows.removeAll { row in
          existing.contains {
            row.isReplay(of: $0, screenshot: a.screenshot)
          }
        }
        if !rows.isEmpty { try record(rows) }
      } else if !scheduled || !rapidLocal || !isLive(a) || !a.loopbackServer
        || !unchangedSnapshot(a, rows)
      {
        try record(rows)
      }
      errors[a.id] = nil
      failures[a.id] = 0
      lastSuccess[a.id] = .now
      blocked[a.id] = nil
      let savePower =
        UserDefaults.standard.object(forKey: "battery") as? Bool != false
        && ProcessInfo.processInfo.isLowPowerModeEnabled
      let scale = a.local ? 1 : (savePower || NSApp?.isActive != true ? 2 : 1)
      next[a.id] = Date.now.addingTimeInterval(
        Double(
          max(a.interval, a.minimumMinutes) * 60 * scale
        ) + (a.local ? -2 : Double.random(in: 0...5)))
    } catch {
      guard !Task.isCancelled, stillMonitoring(a) else { return }
      let count = (failures[a.id] ?? 0) + 1
      failures[a.id] = count
      let failure = error as? Failure
      errors[a.id] =
        error is Codex.ExpiredLogin
        ? error.localizedDescription
        : failure?.message ?? "Sync failed. Check network and response format."
      if let retry = failure?.retry { blocked[a.id] = Date.now.addingTimeInterval(max(60, retry)) }
      next[a.id] = Date.now.addingTimeInterval(min(3600, 60 * pow(2, Double(count - 1))))
      if failure?.message.hasPrefix("Key rejected") == true {
        notify(
          a, "auth-" + Date.now.formatted(date: .numeric, time: .omitted),
          "Access denied. Reconnect this profile.")
      }
      if count == 3 && !inactiveLogins.contains(a.id) {
        notify(
          a, "failed-" + Date.now.formatted(date: .numeric, time: .omitted),
          "Repeated synchronization failures")
      }
    }
  }
  func attempt(_ action: () throws -> Void) {
    do { try action() } catch { message = error.localizedDescription }
  }
}
