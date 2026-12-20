import AppKit
import Foundation

/// Directory events are a hint. The normal scheduler also checks for missed changes.
@MainActor final class SourceMonitor {
  private var watchers = [String: DispatchSourceFileSystemObject]()
  private var pending = [String: Task<Void, Never>]()
  private struct Stamp: Equatable {
    let modified: Date?
    let inode: UInt64?
    init(_ id: UUID) {
      let attributes = try? FileManager.default.attributesOfItem(atPath: Capture.file(id).path)
      modified = attributes?[.modificationDate] as? Date
      inode = attributes?[.systemFileNumber] as? UInt64
    }
  }
  private var processing = Set<UUID>()
  private var dirty = [UUID: String]()
  private var stamps = [UUID: Stamp]()
  private final class Observers {
    let center: NotificationCenter
    var tokens = [NSObjectProtocol]()
    init(_ center: NotificationCenter) { self.center = center }
    deinit { for token in tokens { center.removeObserver(token) } }
  }
  private let observers: Observers
  private var wakeTask: Task<Void, Never>?
  weak var store: Store?
  init(_ store: Store, center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
    self.store = store
    observers = Observers(center)
    observers.tokens.append(
      center.addObserver(
        forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.sleep() }
      })
    observers.tokens.append(
      center.addObserver(
        forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.wake() }
      })
  }
  func sleep() {
    wakeTask?.cancel()
    wakeTask = nil
    guard let store, !store.sleeping else { return }
    store.prepareForSleep()
    for task in pending.values { task.cancel() }
    pending.removeAll()
    dirty.removeAll()
    for watcher in watchers.values { watcher.cancel() }
    watchers.removeAll()
  }
  func wake(delay: Duration = .seconds(2)) {
    guard let store else { return }
    wakeTask?.cancel()
    wakeTask = Task { [weak self, weak store] in
      do { try await Task.sleep(for: delay) } catch { return }
      guard let self, let store, !Task.isCancelled else { return }
      store.sleeping = false
      if let end = store.liveUntil, end <= .now {
        store.liveUntil = nil
        if store.liveAccounts.isEmpty {
          store.liveWorker?.cancel()
          store.liveWorker = nil
        }
        store.restartRapidChecks()
      }
      self.update()
      let settings = store.livePreferences ?? .standard
      if store.worker != nil, settings.object(forKey: "detectLogins") as? Bool != false,
        !ProcessInfo.processInfo.isLowPowerModeEnabled
      {
        store.checkRecoverableLogins()
      }
      if settings.object(forKey: "wake") as? Bool != false {
        await store.refresh(due: true, waitForCompletion: false)
      }
    }
  }
  func update() {
    guard let store, !store.sleeping else { return }
    let hooked = Set(store.data.accounts.filter { $0.isHook && $0.watchedFolder != nil }.map(\.id))
    stamps = stamps.filter { hooked.contains($0.key) }
    for id in hooked where stamps[id] == nil { stamps[id] = Stamp(id) }
    for id in hooked where stamps[id] != Stamp(id) {
      changed(Capture.file(id).deletingLastPathComponent().path)
    }
    let folders = Set(store.data.accounts.compactMap(\.watchedFolder))
    for path in Set(watchers.keys).subtracting(folders) {
      watchers.removeValue(forKey: path)?.cancel()
      pending.removeValue(forKey: path)?.cancel()
    }
    for path in folders where watchers[path] == nil {
      let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
      guard descriptor >= 0 else { continue }
      let source = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
      source.setCancelHandler { close(descriptor) }
      source.setEventHandler { [weak self] in
        MainActor.assumeIsolated {
          guard let self, let current = self.watchers[path], current.handle == descriptor else {
            return
          }
          if !current.data.intersection([.delete, .rename]).isEmpty {
            self.watchers.removeValue(forKey: path)?.cancel()
            self.update()
          }
          self.changed(path)
        }
      }
      watchers[path] = source
      source.resume()
    }
  }
  func changed(_ path: String) {
    // A steady stream of tokens must not keep postponing the next sample.
    guard store?.sleeping == false, pending[path] == nil else { return }
    pending[path] = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
      guard let self, let store else { return }
      pending[path] = nil
      for a in store.data.accounts where a.watchedFolder == path {
        if a.isHook {
          let stamp = Stamp(a.id)
          guard stamps[a.id] != stamp else { continue }
          stamps[a.id] = stamp
        }
        dirty[a.id] = path
        guard processing.insert(a.id).inserted else { continue }
        Task { [weak self, weak store] in
          guard let self, let store else { return }
          defer { processing.remove(a.id) }
          while dirty[a.id] != nil {
            await store.jobs[a.id]?.value
            guard let latestPath = dirty.removeValue(forKey: a.id),
              let current = store.data.accounts.first(where: { $0.id == a.id }),
              current.watchedFolder == latestPath
            else { continue }
            // Include every change seen while waiting in this one read.
            await store.refresh(a.id)
          }
        }
      }
    }
  }
}
extension Account {
  var watchedFolder: String? {
    guard automatic, enabled, interval != 0 else { return nil }
    if isHook { return Capture.file(id).deletingLastPathComponent().path }
    if screenshot && !endpoint.isEmpty { return endpoint }
    return nil
  }
}
