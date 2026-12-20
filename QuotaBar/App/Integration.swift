import AppIntents
import Foundation
import WidgetKit

@MainActor enum AppContext {
  static weak var current: Store?
  static func ready(lookup: () -> Store? = { AppContext.current }) async throws -> Store {
    for _ in 0..<40 {
      try Task.checkCancellation()
      if let store = lookup() {
        guard store.db != nil else { throw Failure("Open QuotaBar to recover usage history.") }
        guard !store.importing else { throw Failure("Wait for database maintenance to finish.") }
        return store
      }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw Failure("QuotaBar is still starting. Try again.")
  }
  static func pinnedReport(_ s: Store) -> String {
    let lines = s.pinned.map { a in
      var parts = [a.name]
      if let status = s.status(a) { parts.append(status) }
      if let r = s.primary(a) {
        parts += [
          r.series, r.summary, r.provenance, r.time.formatted(date: .abbreviated, time: .shortened),
        ]
      } else {
        parts.append("No reading yet")
      }
      return parts.joined(separator: " · ")
    }
    return lines.isEmpty ? "No pinned accounts" : lines.joined(separator: "\n")
  }
}
struct QuotaShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: RefreshQuota(), phrases: ["Refresh \(.applicationName) usage"],
      shortTitle: "Refresh usage", systemImageName: "arrow.clockwise")
    AppShortcut(
      intent: PinnedQuota(), phrases: ["Show pinned usage in \(.applicationName)"],
      shortTitle: "Pinned usage", systemImageName: "pin")
  }
}
struct RefreshQuota: AppIntent {
  static let title: LocalizedStringResource = "Refresh QuotaBar Usage"
  static let openAppWhenRun = true
  static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
  @MainActor func perform() async throws -> some IntentResult {
    let s = try await AppContext.ready()
    guard !s.demo else { throw Failure("Refresh is unavailable in demo mode.") }
    let targets = s.data.accounts.filter { $0.enabled && $0.automatic && $0.linked == nil }
    guard !targets.isEmpty else { throw Failure("No automatic accounts are enabled.") }
    let started = Date.now
    let previous = s.lastSuccess
    await s.refresh()
    try Task.checkCancellation()
    guard
      targets.contains(where: { a in
        guard let success = s.lastSuccess[a.id], s.status(a) == nil else { return false }
        return success >= started || success != previous[a.id]
      })
    else { throw Failure("No account refreshed. Check account status in QuotaBar.") }
    return .result()
  }
}
struct PinnedQuota: AppIntent {
  static let title: LocalizedStringResource = "Show Pinned Quota"
  static let openAppWhenRun = true
  static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
  @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
    let s = try await AppContext.ready()
    return .result(value: AppContext.pinnedReport(s))
  }
}
extension Store {

  func widgetSnapshot(favorite: String) -> WidgetSnapshot {
    var result = WidgetSnapshot()
    var sources = Set<UUID>()
    for a in pinned where availableForIndicator(a) {
      guard let reading = primary(a), let product = a.metadata?.id,
        sources.insert(a.linked ?? a.id).inserted
      else { continue }
      result.items.append(
        .init(
          product: product, slot: result.items.count + 1, percent: reading.validPercent,
          reset: reading.reset, nextReset: nextReset(a), observed: reading.time))
    }
    result.favorite =
      result.items.first { $0.product == favorite }?.product ?? result.items.first?.product
    return result
  }
  func publishWidget(force: Bool = false) {
    guard !demo, let group = Bundle.main.object(forInfoDictionaryKey: "QuotaGroup") as? String,
      !group.isEmpty, let suite = UserDefaults(suiteName: group)
    else { return }
    let defaults = UserDefaults.standard
    let snapshot = widgetSnapshot(
      favorite: defaults.string(forKey: "widgetFavorite") ?? "")
    guard let bytes = try? PropertyListEncoder().encode(snapshot) else { return }
    if let data = suite.data(forKey: WidgetSnapshot.key),
      let old = try? PropertyListDecoder().decode(WidgetSnapshot.self, from: data), old == snapshot,
      data == bytes
    {
      return
    }
    suite.removeObject(forKey: "capacity")
    suite.set(bytes, forKey: WidgetSnapshot.key)
    let delay = 900 + lastWidgetRefresh.timeIntervalSinceNow
    if !force && delay > 0 {
      guard widgetReload == nil else { return }
      widgetReload = Task { [weak self] in
        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
        self?.reloadWidgets()
      }
    } else {
      widgetReload?.cancel()
      reloadWidgets()
    }
  }
  private func reloadWidgets() {
    widgetReload = nil
    lastWidgetRefresh = .now
    WidgetCenter.shared.reloadAllTimelines()
  }
}
