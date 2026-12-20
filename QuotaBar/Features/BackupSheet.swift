import SwiftUI
import UniformTypeIdentifiers

struct BackupSheet: View {
  let s: Store
  let restore: Bool
  @Environment(\.dismiss) var dismiss
  @State private var password = ""
  @State private var confirmation = ""
  @State private var file: URL?
  @State private var streamed: StreamBackup.Review?
  @State private var preview: Archive?
  @State private var review: LibraryMerge?
  init(
    s: Store, restore: Bool, reviewed: (Archive, LibraryMerge)? = nil,
    stream: (URL, String, StreamBackup.Review)? = nil
  ) {
    self.s = s
    self.restore = restore
    _preview = State(initialValue: reviewed?.0)
    _file = State(initialValue: stream?.0)
    _password = State(initialValue: stream?.1 ?? "")
    _streamed = State(initialValue: stream?.2)
    _review = State(initialValue: stream?.2.merge ?? reviewed?.1)
  }
  private var merging: Bool { !s.data.accounts.isEmpty || !s.data.plans.isEmpty }
  @State private var error = ""
  @State private var busy = false
  private var legacy: Bool { restore && file?.pathExtension.lowercased() == "json" }
  private var ready: Bool {
    if restore { return file != nil && (legacy || !password.isEmpty) }
    return password.count >= 12 && password == confirmation
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(
        restore ? (merging ? "Merge backup" : "Restore backup") : "Encrypted backup",
        systemImage: "lock.shield"
      ).font(
        .title2.bold())
      if let review {
        MergePreview(review: review, streamCount: streamed?.count)
      } else {
        if restore {
          HStack {
            Button("Choose backup…") { pick() }
            Text(file?.lastPathComponent ?? "Choose a .qbar or legacy .json file").lineLimit(1)
          }
        }
        if legacy {
          Text("This legacy JSON file is unencrypted.")
        } else {
          SecureField("Backup password", text: $password).accessibilityIdentifier("backupPassword")
          if !restore {
            SecureField("Repeat password", text: $confirmation).accessibilityIdentifier(
              "backupConfirmation")
            Text(
              "Use at least 12 characters. Store the password separately. QuotaBar cannot recover it."
            )
            if !confirmation.isEmpty && password != confirmation {
              Text("Passwords differ.").foregroundStyle(.orange)
            }
          }
        }
        Text(
          "Encrypted files up to 2 GiB include profiles, readings and any legacy billing records. Keychain credentials and CLI sessions stay on this Mac."
        ).font(.caption).foregroundStyle(.secondary)
      }
      if !error.isEmpty { Text(error).foregroundStyle(.red) }
      HStack {
        if busy {
          ProgressView(restore ? (review == nil ? "Verifying…" : "Importing…") : "Encrypting…")
            .controlSize(.small)
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button(
          review != nil
            ? (merging ? "Merge" : "Restore") : restore ? "Preview" : "Save encrypted backup…"
        ) {
          perform()
        }.disabled(review == nil ? !ready : !(streamed?.changes ?? review?.hasChanges ?? false))
          .keyboardShortcut(
            .defaultAction
          )
          .accessibilityIdentifier("backupAction")
      }
    }.padding(24).frame(width: 470).disabled(busy).interactiveDismissDisabled(busy)
  }
  func pick() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json, UTType(filenameExtension: "qbar") ?? .data]
    if panel.runModal() == .OK {
      file = panel.url
      error = ""
      password = ""
    }
  }
  func perform() {
    if let streamed, let file, let db = s.db {
      guard !s.importing else { return }
      let pass = password
      let local = s.data
      busy = true
      s.importing = true
      for job in s.jobs.values { job.cancel() }
      Task {
        defer {
          busy = false
          s.importing = false
        }
        do {
          let paged = s.paged
          let result = try await Task.detached {
            _ = try StreamBackup.inspect(
              file, password: pass, local: local, database: db, confirm: streamed)
            return try db.load(snapshot: paged)
          }.value
          s.data = result
          s.historyRevision &+= 1
          s.signals?.update()
          s.publishWidget(force: true)
          password = ""
          s.message =
            "Imported \(streamed.merge.additions.accounts.count) profiles and \(streamed.count) readings."
          dismiss()
        } catch { self.error = error.localizedDescription }
      }
      return
    }
    if let preview, let review {
      do {
        try s.merge(preview, reviewed: review)
        s.message =
          "Imported \(review.additions.accounts.count) profiles and \(review.additions.history.count) readings."
        dismiss()
      } catch { self.error = error.localizedDescription }
      return
    }
    let url: URL
    if restore {
      guard let file else { return }
      url = file
    } else {
      let panel = NSSavePanel()
      panel.nameFieldStringValue = "QuotaBar.qbar"
      panel.allowedContentTypes = [UTType(filenameExtension: "qbar") ?? .data]
      guard panel.runModal() == .OK, let selected = panel.url else { return }
      url = selected
    }
    let pass = password
    let isJSON = legacy
    let state = s.data
    guard let database = s.db else {
      error = "Storage unavailable."
      return
    }
    busy = true
    error = ""
    Task {
      defer { busy = false }
      do {
        if restore {
          if !isJSON, try StreamBackup.matches(url) {
            let assessment = try await Task.detached {
              try StreamBackup.inspect(url, password: pass, local: state, database: database)
            }.value
            streamed = assessment
            review = assessment.merge
            return
          }
          let result = try await Task.detached {
            let incoming = try Backup.read(url, password: isJSON ? nil : pass)
            return (incoming, try LibraryMerge(local: database.load(), incoming: incoming))
          }.value
          preview = result.0
          review = result.1
          password = ""
        } else {
          try await Task.detached {
            try StreamBackup.write(database, to: url, password: pass)
          }.value
          password = ""
          confirmation = ""
          s.message = "Encrypted backup saved."
          dismiss()
        }
      } catch { self.error = error.localizedDescription }
    }
  }
}

struct MergePreview: View {
  let review: LibraryMerge
  var streamCount: Int?
  var body: some View {
    let additions = review.additions
    Text(
      "Add \(additions.accounts.count) profiles · \(streamCount ?? additions.history.count) readings"
    ).bold()
    Text(
      "\(review.matched) matching profiles · \(review.skipped) readings skipped"
    ).font(.caption)
    ScrollView {
      LazyVStack(alignment: .leading) {
        ForEach(additions.accounts) { a in Text(a.product + " · " + a.name) }
        if !additions.plans.isEmpty {
          Text("Includes legacy billing records for backup compatibility.").foregroundStyle(
            .secondary)
        }
        ForEach(review.conflicts.indices, id: \.self) { i in
          Label("Skipped " + review.conflicts[i], systemImage: "exclamationmark.triangle")
            .foregroundStyle(.orange)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.frame(maxHeight: 150)
    Text(
      (review.hasChanges || (streamCount ?? 0) > 0)
        ? "Local settings and keys stay unchanged. New accounts start paused."
        : "No new records to import.")
  }
}
