import AppKit
import SwiftUI
import Testing

@testable import QuotaBar

#if !SWIFT_PACKAGE
  @Suite(.serialized) @MainActor struct InterfaceTests {
    @Test func cancelReconnectFromStatus() async throws {
      let store = Store(vault: MemoryVault(), memory: true)
      let login = LoginCandidate(
        tool: .agy, directory: "", state: .connected, email: "person@example.org")
      let account = login.draft()
      try store.commit(Archive(accounts: [account]))
      store.setup.privateAuthenticate = { _ in try await Task.sleep(for: .seconds(10)) }
      store.setup.reconnect(account, store: store)
      let status = ReconnectStatus(s: store)
      #expect(status.target.contains(login.email) && status.target.contains("Antigravity"))
      #expect(status.actionTitle == "Cancel")
      let app = window(status.action.fixedSize())
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(store.setup.waiting == nil && store.setup.reconnecting == nil)
      #expect(store.setup.note.isEmpty && store.logins.signingIn == nil)
      #expect(store.data.history.isEmpty)
    }
    @Test func switchSavedAntigravity() async throws {
      let store = Store(vault: MemoryVault(), memory: true)
      let login = LoginCandidate(
        tool: .agy, directory: "", state: .connected, email: "saved@example.org")
      var account = login.draft()
      account.interval = 0
      try store.commit(Archive(accounts: [account]))
      store.markInactive(account)
      store.setup.privateAuthenticate = { _ in }
      store.setup.verifyLogin = { _ in login }
      let card = AccountCard(s: store, a: account, compact: false) { _ in }
      let app = window(card.primaryAction.fixedSize())
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(store.setup.reconnecting == account.id)
      #expect(store.setup.waiting == nil)
      #expect(store.data.accounts == [account])
      #expect(store.inactiveLogins.isEmpty)
    }
    @Test func quickSharedSetup() async throws {
      for name in ["ChatGPT", "Claude"] {
        let store = Store(vault: MemoryVault(), client: Fixture(), memory: true)
        let tool: LoginTool = name == "ChatGPT" ? .codex : .claude
        let login = LoginCandidate(
          tool: tool, directory: LoginDiscovery.canonical(tool.home), state: .connected,
          email: "example@example.com")
        let owner = login.draft()
        try store.commit(Archive(accounts: [owner]))
        Connections(s: store).openProduct(name)
        let item = try #require(store.editor)
        var sheet = EditSheet(s: store, item: item)
        sheet.probeLogin = { _, _ in login }
        let app = window(sheet.frame(width: 450, height: 430, alignment: .topLeading))
        app.setContentSize(NSSize(width: 450, height: 430))
        defer { app.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(330))
        try await click(app, x: 85, y: 151)
        let linked = try #require(store.data.accounts.first { $0.product == name })
        #expect(linked.linked == owner.id && linked.automatic)
        #expect(store.data.accounts.count == 2)
      }
    }
    @Test func addSecondAntigravityLogin() async throws {
      let store = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let old = LoginCandidate(
        tool: .agy, directory: "", state: .connected, email: "first@example.com")
      let new = LoginCandidate(
        tool: .agy, directory: "", state: .connected, email: "second@example.com", plan: "Pro")
      try store.commit(Archive(accounts: [old.draft()]))
      Connections(s: store).openProduct("Antigravity")
      guard case .account(let draft) = store.editor else {
        Issue.record("Missing account sheet")
        return
      }
      #expect(draft.automatic)
      let app = window(
        AntigravityConnect(s: store, probe: { new }).frame(
          width: 440, height: 400, alignment: .topLeading))
      app.setContentSize(NSSize(width: 440, height: 400))
      defer { app.orderOut(nil) }
      try await Task.sleep(for: .milliseconds(350))
      try await click(app, x: 85, y: 224)
      #expect(store.data.accounts.count == 2)
      let added = try #require(store.data.accounts.first { $0.boundEmail == new.email })
      #expect(added.name == new.email && added.tier == new.plan)
      #expect(added.enabled && added.automatic && added.interval == 5)
      #expect(store.logins.existing(old, in: store.data.accounts)?.name == old.email)
      #expect(store.setup.waiting == nil)
    }
    @Test(.enabled(if: ProcessInfo.processInfo.environment["QB_VOICEOVER"] == "1"))
    func accountAccessibility() async throws {
      let s = Store(demo: true)
      let a = try #require(s.data.accounts.first)
      let app = window(AccountCard(s: s, a: a, compact: false) { _ in }.frame(width: 350))
      app.alphaValue = 1
      app.ignoresMouseEvents = false
      app.makeKeyAndOrderFront(nil)
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      for _ in 0..<30 {
        if !(view.accessibilityChildren() ?? []).isEmpty { break }
        try await Task.sleep(for: .milliseconds(100))
      }
      try #require(
        !(view.accessibilityChildren() ?? []).isEmpty,
        "The hosted view exposed no accessibility children. Run with VoiceOver active.")
      var labels = [String]()
      func inspect(_ node: Any, depth: Int) {
        guard depth < 16, let element = node as? NSAccessibilityProtocol else { return }
        if let label = element.accessibilityLabel() { labels.append(label) }
        if let title = element.accessibilityTitle() { labels.append(title) }
        for child in element.accessibilityChildren() ?? [] { inspect(child, depth: depth + 1) }
      }
      inspect(view, depth: 0)
      #expect(labels.contains { $0.contains("Actions for " + a.name) })
      #expect(labels.contains { $0.contains("Lowest remaining") })
    }
    @Test func accountMoveActions() throws {
      let store = Store(demo: true)
      let original = store.data.accounts
      let a = try #require(original.first)
      let card = AccountCard(s: store, a: a, compact: false, edit: { _ in }, canReorder: true)
      card.move(-1)
      #expect(store.data.accounts == original)
      card.move(1)
      #expect(store.data.accounts.last == a)
      card.move(-1)
      #expect(store.data.accounts == original)
    }
    @Test func saveAcrossTabs() async throws {
      let s = Store(demo: true)
      let original = try #require(s.data.accounts.first)
      let app = window(EditSheet(s: s, item: .account(original)))
      app.setContentSize(NSSize(width: 535, height: 510))
      defer { app.orderOut(nil) }
      try await click(app, x: 486, y: 155)
      try await click(app, x: 150, y: 55)
      try await click(app, x: 248, y: 55)
      try await click(app, x: 485, y: 118)
      try await click(app, x: 70, y: 55)
      try await click(app, x: 490, y: 479)
      let saved = try #require(s.data.accounts.first)
      #expect(saved.pinned != original.pinned)
      #expect(saved.enabled != original.enabled)
      #expect(saved.name == original.name && saved.id == original.id)
    }
    @Test func cancelProfileChange() async throws {
      let s = Store(demo: true)
      let original = try #require(s.data.accounts.first)
      let app = window(EditSheet(s: s, item: .account(original)))
      app.setContentSize(NSSize(width: 535, height: 510))
      defer { app.orderOut(nil) }
      try await click(app, x: 486, y: 155)
      try await click(app, x: 425, y: 479)
      #expect(s.data.accounts.first == original)
    }
    @Test func dashboardLayouts() async throws {
      let store = Store(demo: true)
      for page in [
        "Overview", "All Accounts", "Providers", "Usage Analytics", "Spending", "Settings",
      ] {
        store.page = page
        let app = window(Dashboard(s: store).frame(width: 940, height: 640))
        app.setContentSize(NSSize(width: 940, height: 640))
        defer { app.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(350))
        let v = try #require(app.contentView)
        let rep = try #require(v.bitmapImageRepForCachingDisplay(in: v.bounds))
        v.cacheDisplay(in: v.bounds, to: rep)
        #expect(rep.pixelsWide >= 940 && rep.pixelsHigh >= 640)
      }
    }
    @Test func focusOneAccount() async throws {
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let a = Account(product: "Ollama Local", name: "Local", automatic: true)
      let b = Account(
        product: "Ollama Local", name: "Other", endpoint: "http://127.0.0.1:12000", automatic: true)
      try s.commit(Archive(accounts: [a, b]))
      let app = window(AccountLiveSwitch(s: s, a: a).fixedSize())
      defer {
        app.orderOut(nil)
        s.clearLiveAccounts()
      }
      try await center(app)
      #expect(s.isLive(a) && !s.isLive(b))
      #expect(s.current(a).count == 4 && s.current(b).isEmpty)
      try await center(app)
      #expect(s.liveAccounts.isEmpty && s.liveWorker == nil)
    }
    @Test func manualScheduleStaysManual() async throws {
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let a = Account(product: "Ollama Local", name: "Local", interval: 0, automatic: true)
      try s.commit(Archive(accounts: [a]))
      let app = window(AccountLiveSwitch(s: s, a: a).fixedSize())
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(s.liveAccounts.isEmpty && s.current(a).isEmpty)
    }
    @Test func clearIndividualSettings() async throws {
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let a = Account(product: "Ollama Local", name: "Local", automatic: true)
      try s.commit(Archive(accounts: [a]))
      s.setAccountLive(a, true)
      s.setContinuous(true)
      let app = window(ClearLiveAccounts(s: s).fixedSize())
      defer {
        app.orderOut(nil)
        s.setContinuous(false)
      }
      try await center(app)
      #expect(s.liveAccounts.isEmpty && s.continuous && s.isLive(a))
    }
    @Test func serviceRefresh() async throws {
      let client = ServiceReply(
        body: #"{"success":true,"data":{"remainingCredits":98,"planCredits":100}}"#)
      let v = MemoryVault()
      let s = Store(vault: v, client: client, memory: true, paginate: true)
      let a = Account(product: "Firecrawl", name: "Team", interval: 0, automatic: true)
      try v.set("fixture", a.id)
      try s.commit(Archive(accounts: [a]))
      let card = AccountCard(s: s, a: a, compact: false) { _ in }
      let app = window(card.primaryAction.frame(width: 300, height: 60))
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(s.primary(a)?.percent == 98)
      #expect(s.primary(a)?.source == "Firecrawl API")
    }
    @Test func rapidPreference() async throws {
      let suite = UUID().uuidString
      let prefs = try #require(UserDefaults(suiteName: suite))
      defer { prefs.removePersistentDomain(forName: suite) }
      let store = Store(vault: MemoryVault(), client: Fixture(), memory: true, preferences: prefs)
      let app = window(RapidLocalSwitch(s: store).fixedSize())
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(store.rapidLocal && store.liveUntil == nil)
      let second = Store(vault: MemoryVault(), client: Fixture(), memory: true, preferences: prefs)
      #expect(second.rapidLocal)
      try await center(app)
      #expect(!store.rapidLocal)
    }
    @Test func hubScope() async throws {
      var identity = "sample"
      let app = window(
        HubScope(identity: Binding(get: { identity }, set: { identity = $0 })).fixedSize())
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(identity == "org/sample")
    }
    @Test func streamConfirmation() async throws {
      let s = Store(vault: MemoryVault(), memory: true, paginate: true)
      let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".qbar")
      defer { try? FileManager.default.removeItem(at: file) }
      let source = try DatabaseManager(memory: true)
      let a = Account(name: "Restored")
      try source.save(Archive(accounts: [a]))
      try source.record((0..<301).map { Reading(account: a.id, used: Decimal($0)) })
      let pass = "Fixture password"
      try StreamBackup.write(source, to: file, password: pass)
      let target = try #require(s.db)
      let review = try StreamBackup.inspect(file, password: pass, local: s.data, database: target)
      let app = window(BackupSheet(s: s, restore: true, stream: (file, pass, review)))
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      try await click(app, x: view.bounds.width - 55, y: view.bounds.height - 36)
      for _ in 0..<100 where s.importing { try await Task.sleep(for: .milliseconds(50)) }
      #expect(!s.importing)
      #expect(s.data.accounts.first?.enabled == false)
      #expect(s.data.history.count == 1)
      #expect(
        try target.count(
          ExportSelection(accounts: [a.id], metric: "", from: .distantPast, to: .distantFuture))
          == 301)
    }
    func window<V: View>(_ root: V) -> NSWindow {
      _ = NSApplication.shared
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 740, height: 760), styleMask: [.titled],
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.alphaValue = 0
      window.ignoresMouseEvents = true
      window.contentView = NSHostingView(rootView: root)
      window.orderBack(nil)
      window.contentView?.layoutSubtreeIfNeeded()
      window.displayIfNeeded()
      return window
    }
    func click(_ app: NSWindow, x: CGFloat, y: CGFloat) async throws {
      try await Task.sleep(for: .milliseconds(150))
      let view = try #require(app.contentView)
      let point = view.convert(NSPoint(x: x, y: y), to: nil)
      let events = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
        try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: app.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
        app.postEvent(events[1], atStart: true)
      }
      app.sendEvent(events[0])
      try await Task.sleep(for: .milliseconds(150))
    }
    func center(_ app: NSWindow) async throws {
      let view = try #require(app.contentView)
      try await click(app, x: view.bounds.midX, y: view.bounds.midY)
    }
    @Test func openCodeSetup() async throws {
      let store = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let app = window(OpenCodeSetup(s: store).frame(width: 300, height: 60))
      defer { app.orderOut(nil) }
      try await center(app)
      guard case .account(let a) = store.editor else {
        Issue.record("Missing profile editor")
        return
      }
      #expect(a.automatic && a.product == "OpenCode")
      #expect(store.data.accounts.isEmpty)
    }
    @Test func providerMute() async throws {
      let suite = UUID().uuidString
      let prefs = try #require(UserDefaults(suiteName: suite))
      let app = window(ProviderMute("OpenCode").fixedSize().defaultAppStorage(prefs))
      defer {
        app.orderOut(nil)
        prefs.removePersistentDomain(forName: suite)
      }
      try await center(app)
      #expect(prefs.bool(forKey: "mute.OpenCode"))
      try await center(app)
      #expect(!prefs.bool(forKey: "mute.OpenCode"))
    }
    @Test func snoozeAndResume() async throws {
      let suite = UUID().uuidString
      let prefs = try #require(UserDefaults(suiteName: suite))
      let app = window(
        SnoozeControl(
          until: Binding(
            get: { prefs.double(forKey: "snooze") }, set: { prefs.set($0, forKey: "snooze") })
        ).fixedSize().frame(width: 450, height: 60, alignment: .leading))
      defer {
        app.orderOut(nil)
        prefs.removePersistentDomain(forName: suite)
      }
      try await click(app, x: 50, y: 30)
      let remaining = prefs.double(forKey: "snooze") - Date.now.timeIntervalSince1970
      #expect((3595...3601).contains(remaining))
      let resumed = window(
        SnoozeControl(
          until: Binding(
            get: { prefs.double(forKey: "snooze") }, set: { prefs.set($0, forKey: "snooze") })
        ).fixedSize().frame(width: 450, height: 60, alignment: .leading))
      defer { resumed.orderOut(nil) }
      try await click(resumed, x: 50, y: 30)
      #expect(prefs.double(forKey: "snooze") == 0)
    }
    @Test func continuousPreference() async throws {
      let suite = UUID().uuidString
      let prefs = try #require(UserDefaults(suiteName: suite))
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true, preferences: prefs)
      let app = window(ContinuousSwitch(s: s).fixedSize())
      defer {
        app.orderOut(nil)
        s.setContinuous(false)
        prefs.removePersistentDomain(forName: suite)
      }
      try await center(app)
      #expect(s.continuous && prefs.bool(forKey: "continuousLive"))
      try await center(app)
      #expect(!s.continuous && !prefs.bool(forKey: "continuousLive"))
    }
    @Test func poolSharing() async throws {
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let a = Account(name: "Source")
      let b = Account(name: "Member")
      try s.commit(Archive(accounts: [a, b]))
      var selection: UUID? = b.id
      let control = ShareQuotaButton(
        s: s, source: a, members: [b], member: Binding(get: { selection }, set: { selection = $0 }),
        model: nil)
      let app = window(control.frame(width: 320, height: 80))
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(s.data.accounts.last?.poolSource == a.id)
      #expect(selection == nil)
    }
    @Test func historyNavigation() async throws {
      var trail = [HistoryCursor]()
      let cursor = HistoryCursor(time: 1, row: 5)
      let app = window(
        HistoryNavigation(
          trail: Binding(get: { trail }, set: { trail = $0 }), revision: .constant(0), next: cursor
        ).fixedSize())
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      try await click(app, x: view.bounds.width - 26, y: view.bounds.midY)
      #expect(trail == [cursor])
      try await click(app, x: 27, y: view.bounds.midY)
      #expect(trail.isEmpty)
    }
    @Test func liveStartStop() async throws {
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let a = Account(product: "Ollama Local", name: "Local", automatic: true)
      try s.commit(Archive(accounts: [a]))
      let app = window(LiveControl(s: s).frame(width: 320, height: 80))
      defer {
        app.orderOut(nil)
        if s.liveUntil != nil { s.toggleLive() }
      }
      try await center(app)
      #expect(s.liveUntil != nil)
      #expect(s.lastSuccess[a.id] != nil)
      try await center(app)
      #expect(s.liveUntil == nil)
      #expect(s.liveWorker == nil)
    }
    @Test func accountRefresh() async throws {
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let a = Account(product: "Ollama Local", name: "Local", interval: 0, automatic: true)
      try s.commit(Archive(accounts: [a]))
      let card = AccountCard(s: s, a: a, compact: false) { _ in }
      let app = window(card.primaryAction.frame(width: 320, height: 80))
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(s.current(a).count == 4)
      #expect(s.data.accounts.first?.interval == 0)
    }
    @Test func resumeProfile() async throws {
      let s = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let a = Account(product: "Ollama Local", name: "Local", automatic: true, enabled: false)
      try s.commit(Archive(accounts: [a]))
      let card = AccountCard(s: s, a: a, compact: false) { _ in }
      let app = window(card.primaryAction.frame(width: 320, height: 80))
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(s.data.accounts.first?.enabled == true)
      #expect(s.lastSuccess[a.id] != nil)
    }
    @Test func onboardingActions() async throws {
      let store = Store(vault: MemoryVault(), memory: true)
      let first = StartHere(s: store)
      for name in StartHere.services {
        let app = window(first.service(name).frame(width: 560))
        defer { app.orderOut(nil) }
        try await center(app)
        guard case .account(let draft) = store.editor else {
          Issue.record("Service did not open a draft")
          continue
        }
        #expect(draft.product == name && draft.automatic)
        #expect(store.data.accounts.isEmpty)
        store.editor = nil
      }
      let app = window(HStack(spacing: 16) { first.alternatives }.fixedSize())
      defer { app.orderOut(nil) }
      let bounds = try #require(app.contentView?.bounds)
      try await click(app, x: 46, y: bounds.midY)
      #expect(store.adding)
      try await click(app, x: bounds.maxX - 45, y: bounds.midY)
      #expect(store.editor != nil)
    }

    @Test func releasePreviews() async throws {
      let folder = ProcessInfo.processInfo.environment["QB_PREVIEWS"]
      for empty in [true, false] {
        let store = Store(vault: MemoryVault(), client: Fixture(), memory: true)
        if !empty {
          let work = Account(
            product: "Codex", name: "Studio", color: "Indigo", tier: "Pro", automatic: true,
            pinned: true)
          let personal = Account(
            product: "Claude Code", name: "Personal", color: "Orange", automatic: true)
          let profiles = [work, personal]
          let rows = profiles.enumerated().map { i, a in
            Reading(
              account: a.id, time: Date.now.addingTimeInterval(-120), source: a.signalSource,
              metric: "Usage %", window: "5 hours", used: i == 0 ? 32 : 81, limit: 100,
              reset: Date.now.addingTimeInterval(i == 0 ? 7200 : 3600))
          }
          try store.commit(Archive(accounts: profiles, history: rows), append: rows)
          for a in profiles {
            store.lastSuccess[a.id] = rows[0].time
            #expect(store.connection(a) == .monitoring)
          }
        }
        if !empty {
          let menu = window(Popover(s: store).background(Color(nsColor: .windowBackgroundColor)))
          defer { menu.orderOut(nil) }
          let content = try #require(menu.contentView)
          menu.setContentSize(content.fittingSize)
          for dark in [false, true] {
            menu.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try await Task.sleep(for: .milliseconds(350))
            let area = content.bounds
            #expect(area.width == 372 && area.height < 660)
            let rep = try #require(content.bitmapImageRepForCachingDisplay(in: area))
            content.cacheDisplay(in: area, to: rep)
            if let folder {
              let data = try #require(rep.representation(using: .png, properties: [:]))
              try data.write(
                to: URL(fileURLWithPath: folder).appending(
                  path: dark ? "menu-dark.png" : "menu.png"))
            }
          }
        }
        let height: CGFloat = empty ? 460 : 475
        let app = window(Dashboard(s: store).frame(width: 1000, height: height))
        app.setContentSize(NSSize(width: 1000, height: height))
        defer { app.orderOut(nil) }
        for dark in [false, true] {
          app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
          try await Task.sleep(for: .milliseconds(400))
          let v = try #require(app.contentView)
          // Capture only the detail pane. Sidebar vibrancy needs a real desktop backdrop.
          let area = NSRect(x: 186, y: 0, width: 814, height: height)
          let rep = try #require(v.bitmapImageRepForCachingDisplay(in: area))
          v.cacheDisplay(in: area, to: rep)
          #expect(rep.pixelsWide >= 814 && rep.pixelsHigh >= Int(height))
          if let folder {
            let data = try #require(rep.representation(using: .png, properties: [:]))
            let name = (empty ? "welcome" : "accounts") + (dark ? "-dark" : "") + ".png"
            try data.write(to: URL(fileURLWithPath: folder).appending(path: name))
          }
        }
      }
    }

    @Test func serviceSelectorRoundTrip() async throws {
      var selected = ""
      let binding = Binding<String>(get: { selected }, set: { selected = $0 })
      let app = window(
        ServiceSelector(products: ["Claude", "Codex"], selection: binding).fixedSize())
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      app.setContentSize(view.fittingSize)
      try await click(app, x: view.bounds.width - 24, y: view.bounds.midY)
      #expect(selected == "Codex")
      try await click(app, x: 16, y: view.bounds.midY)
      #expect(selected.isEmpty)
    }

    @Test func compactMenuManyProfiles() async throws {
      let store = Store(memory: true)
      let products = ["OpenAI compatible", "Claude Code", "Gemini CLI", "Antigravity", "Codex"]
      let profiles = (0..<20).map { i in
        Account(
          product: products[i % products.count],
          name: String(repeating: "Long account ", count: 6) + String(i))
      }
      try store.commit(Archive(accounts: profiles))
      store.online = false
      let app = window(
        Popover(s: store).environment(\.dynamicTypeSize, .accessibility3))
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      app.setContentSize(view.fittingSize)
      try await Task.sleep(for: .milliseconds(350))
      #expect(view.fittingSize.width == 372)
      #expect(view.fittingSize.height <= 660)
      #expect(Popover(s: store).filtered("Codex").count == 4)
    }

    @Test func clearEmptyAccountSearch() async throws {
      var filter = AccountFilter(query: "missing", order: .capacity)
      filter.near = true
      let binding = Binding<AccountFilter>(get: { filter }, set: { filter = $0 })
      let app = window(NoMatchingAccounts(filter: binding).reset.fixedSize())
      defer { app.orderOut(nil) }
      try await center(app)
      #expect(filter == AccountFilter(order: .capacity))
    }

    @Test func refreshAccountsFromKeyboard() async throws {
      let store = Store(vault: MemoryVault(), client: Fixture(), memory: true)
      let account = Account(product: "Ollama Local", name: "Local", automatic: true)
      try store.commit(Archive(accounts: [account]))
      let control = RefreshAccounts(s: store)
      let app = window(Popover(s: store))
      defer { app.orderOut(nil) }
      try await Task.sleep(for: .milliseconds(200))
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero,
          modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: app.windowNumber, context: nil, characters: "r",
          charactersIgnoringModifiers: "r", isARepeat: false, keyCode: 15))
      #expect(app.performKeyEquivalent(with: event))
      for _ in 0..<50 where store.current(account).isEmpty {
        try await Task.sleep(for: .milliseconds(20))
      }
      #expect(store.current(account).count == 4)
      #expect(control.description == "Refresh all accounts")
    }

    @Test func leaveCatalogWithEscape() async throws {
      let store = Store(demo: true)
      store.page = "Providers"
      let app = window(Dashboard(s: store).frame(width: 940, height: 640))
      defer { app.orderOut(nil) }
      try await Task.sleep(for: .milliseconds(300))
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero,
          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: app.windowNumber, context: nil, characters: "\u{1b}",
          charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
      #expect(app.performKeyEquivalent(with: event))
      try await Task.sleep(for: .milliseconds(200))
      #expect(store.page == "All Accounts")
      #expect(store.editor == nil)
    }

    @Test func percentageBoundaries() {
      for (value, visible, spoken) in [
        (0.0, "0%", "0 percent"), (0.2, "<1%", "Less than one percent"), (1.0, "1%", "1 percent"),
        (99.0, "99%", "99 percent"), (99.9, ">99%", "More than 99 percent"),
        (100.0, "100%", "100 percent"),
      ] {
        #expect(UsagePercent.label(value) == visible)
        #expect(UsagePercent.label(value, spoken: true) == spoken)
      }
    }
    @Test func spokenUsageAndProgress() {
      let store = Store(memory: true)
      let id = UUID()
      let reset = Date.now.addingTimeInterval(3600)
      let strip = UsageStrip(reading: Reading(account: id, used: 99.8, limit: 100, reset: reset))
      #expect(strip.spokenValue(at: .now).contains("Less than one percent left, Resets"))
      let nearlyFull = UsageStrip(reading: Reading(account: id, used: 0.1, limit: 100))
      #expect(nearlyFull.spokenValue(at: .now) == "More than 99 percent left")
      #expect(strip.spokenValue(at: reset) == "Reset passed")
      store.active = [id]
      #expect(RefreshAccounts(s: store).description == "Refreshing one account")
      store.active.insert(UUID())
      #expect(RefreshAccounts(s: store).description == "Refreshing 2 accounts")
    }

    @Test func menuFilteringAndResets() throws {
      let store = Store(memory: true)
      let a = Account(product: "Claude", name: "Work")
      let b = Account(product: "Codex", name: "Studio")
      let c = Account(product: "Claude", name: "Personal")
      try store.commit(Archive(accounts: [a, b, c]))
      let menu = Popover(s: store)
      #expect(menu.products == ["Claude", "Codex"])
      #expect(menu.filtered("Claude") == [a, c])
      #expect(menu.filtered("") == [a, b, c])
      try store.commit(Archive(accounts: [a, c]))
      #expect(menu.filtered("Codex") == [a, c])
      let reset = Date.now.addingTimeInterval(5)
      let row = Reading(account: a.id, used: 100, limit: 100, reset: reset)
      let strip = UsageStrip(reading: row)
      #expect(strip.value(at: .now) == "At limit")
      #expect(strip.value(at: reset) == "Reset passed")
      #expect(UsageStrip(reading: Reading(account: a.id, used: 12)).value(at: .now) == "12 used")
    }
    @Test func dashboardDrillDown() async throws {
      let store = Store(demo: true)
      var filter = AccountFilter()
      let binding = Binding<AccountFilter>(get: { filter }, set: { filter = $0 })
      let app = window(PortfolioView(s: store, filter: binding).frame(width: 740))
      defer { app.orderOut(nil) }
      try await click(app, x: 460, y: 30)
      #expect(filter.near)
      try await click(app, x: 655, y: 30)
      #expect(filter.state == .problem)
      try await click(app, x: 90, y: 120)
      #expect(store.page == "Spending")
      try await click(app, x: 280, y: 120)
      #expect(filter.resetSoon)
    }
    @Test func mergeConfirmation() async throws {
      let store = Store(vault: MemoryVault(), memory: true)
      let local = Account(name: "Local")
      try store.commit(Archive(accounts: [local]))
      let a = Account(name: "Imported")
      let incoming = Archive(accounts: [a], history: [Reading(account: a.id, used: 1)])
      let review = try LibraryMerge(local: store.data, incoming: incoming)
      let app = window(BackupSheet(s: store, restore: true, reviewed: (incoming, review)))
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      try await click(app, x: view.bounds.width - 55, y: view.bounds.height - 36)
      #expect(store.data.accounts.count == 2)
      #expect(store.data.accounts.last?.enabled == false)
      #expect(store.data.history.count == 1)
    }
    @Test func discoveryReview() async throws {
      let store = Store(vault: MemoryVault(), memory: true)
      store.logins.accept(
        LoginCandidate(
          tool: .claude, directory: "/tmp/example", state: .connected, email: "demo@example.test"))
      let app = window(DiscoveryStrip(s: store))
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      try await click(app, x: view.bounds.width - 55, y: view.bounds.height / 2)
      #expect(store.adding && store.reviewLogins)
      #expect(store.data.accounts.isEmpty)
    }
    @Test func filtersAndLayout() async throws {
      let store = Store(demo: true)
      var grid = true
      let binding = Binding<Bool>(get: { grid }, set: { grid = $0 })
      let app = window(
        VStack { FilterControls(s: store, f: .constant(AccountFilter()), grid: binding) })
      defer { app.orderOut(nil) }
      let view = try #require(app.contentView)
      try await click(app, x: view.bounds.width - 15, y: view.bounds.height / 2)
      #expect(!grid)
    }
    @Test func saveAndReview() async throws {
      let store = Store(vault: MemoryVault(), memory: true)
      let account = Account(name: "Example")
      let app = window(EditSheet(s: store, item: .account(account)))
      defer { app.orderOut(nil) }
      try await click(app, x: 490, y: 620)
      #expect(store.data.accounts == [account])
      #expect(store.recentConnections == [account.id])
      let review = window(ConnectionSummary(s: store))
      defer { review.orderOut(nil) }
      try await click(review, x: 692, y: 28)
      #expect(store.recentConnections.isEmpty)
    }
  }
#endif

#if !SWIFT_PACKAGE
  extension InterfaceTests {
    @Test func shortcutActions() async throws {
      let prior = AppContext.current
      defer { AppContext.current = prior }
      let client = ServiceReply(body: #"{"key":{"usage":8,"limit":10}}"#)
      let vault = MemoryVault()
      let s = Store(vault: vault, client: client, memory: true)
      AppContext.current = s
      await #expect(throws: Failure.self) { _ = try await RefreshQuota().perform() }
      let a = Account(product: "Tavily", name: "Shortcut", automatic: true, pinned: true)
      try vault.set("fixture", a.id)
      try s.commit(Archive(accounts: [a]))
      _ = try await RefreshQuota().perform()
      #expect(s.lastSuccess[a.id] != nil)
      _ = try await PinnedQuota().perform()
      #expect(AppContext.pinnedReport(s).contains("Shortcut"))
      s.blocked[a.id] = .distantFuture
      await #expect(throws: Failure.self) { _ = try await RefreshQuota().perform() }
    }
  }
#endif
