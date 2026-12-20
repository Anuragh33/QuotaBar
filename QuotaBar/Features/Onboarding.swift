import SwiftUI

struct StartHere: View {
  let s: Store
  @State private var hovered: String?
  static let services = ["ChatGPT", "Claude", "Gemini", "Codex", "Claude Code", "Antigravity"]
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Choose a service to start tracking usage. You can add more accounts later.")
        .foregroundStyle(.secondary)
      if !s.demo { DiscoveryStrip(s: s) }
      VStack(spacing: 0) {
        ForEach(Self.services, id: \.self) { name in
          if name != Self.services.first { Divider() }
          service(name)
        }
      }.padding(.horizontal, 16).background(.background, in: RoundedRectangle(cornerRadius: 12))
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 16) { alternatives }
        VStack(alignment: .leading, spacing: 10) { alternatives }
      }
      HStack {
        Label("Usage history stays on this Mac.", systemImage: "lock")
          .foregroundStyle(.secondary)
        Button("Privacy settings") { s.page = "Settings" }.buttonStyle(.link)
      }.font(.callout)
    }
  }
  @ViewBuilder var alternatives: some View {
    Button("Browse all services") { s.adding = true }.accessibilityIdentifier("browseServices")
    Button("Set up manually") { s.editor = .account(Account()) }.buttonStyle(.link)
  }
  func service(_ name: String) -> some View {
    let detail = Product.catalog.first { $0.id == name }?.connection ?? ""
    return Button {
      Connections(s: s).openProduct(name)
    } label: {
      HStack(spacing: 12) {
        Text(name).font(.headline).frame(minWidth: 106, alignment: .leading)
        Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.leading)
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").foregroundStyle(.secondary)
      }.padding(.vertical, 13).contentShape(Rectangle())
    }.buttonStyle(.plain)
      .background(
        hovered == name ? Color.accentColor.opacity(0.12) : .clear,
        in: RoundedRectangle(cornerRadius: 6)
      )
      .onHover { inside in if inside { hovered = name } else if hovered == name { hovered = nil } }
      .accessibilityLabel("Add " + name + " account")
      .accessibilityHint(detail).accessibilityIdentifier("start." + name)
  }
}

struct DiscoveryStrip: View {
  let s: Store
  var body: some View {
    let found = s.logins.available(s.data.accounts)
    let direct = Connections(s: s).available
    let local = s.logins.localModelCount != nil && !Ollama.hasDefault(s.data.accounts)
    if !found.isEmpty || local {
      HStack {
        Image(systemName: "person.crop.circle.badge.plus").accessibilityHidden(true).font(.title2)
          .foregroundStyle(.tint)
        VStack(alignment: .leading) {
          Text("Available connections · \(found.count + (local ? 1 : 0))").font(.headline)
            .accessibilityAddTraits(.isHeader)
          Text(
            (found.map { $0.tool.label } + (local ? ["Ollama Local"] : [])).joined(separator: " · ")
          ).lineLimit(1).foregroundStyle(
            .secondary
          ).font(.caption)
        }
        Spacer()
        if !direct.isEmpty {
          Button(direct.count == 1 ? "Track account" : "Track \(direct.count) accounts") {
            s.track(direct)
          }.accessibilityHint(direct.map { $0.description }.joined(separator: ", ")).help(
            direct.map { $0.description }.joined(separator: "\n"))
        }
        Button("Review logins") {
          s.reviewLogins = true
          s.adding = true
        }.buttonStyle(.borderedProminent)
      }.panel()
    }
  }
}
extension AccountState {
  var label: some View {
    Label {
      Text(rawValue).foregroundStyle(.primary)
    } icon: {
      Image(systemName: symbol).foregroundStyle(tint)
    }
  }
  var symbol: String {
    switch self {
    case .monitoring: return "checkmark.circle.fill"
    case .syncing: return "arrow.triangle.2.circlepath"
    case .waiting: return "clock"
    case .problem: return "exclamationmark.triangle.fill"
    case .paused: return "pause.circle"
    case .manual: return "hand.tap"
    }
  }
  var tint: Color {
    switch self {
    case .monitoring: return .green
    case .syncing: return .blue
    case .problem: return .orange
    default: return .secondary
    }
  }
}
struct ConnectionSummary: View {
  let s: Store
  var body: some View {
    let saved = s.data.accounts.filter { s.recentConnections.contains($0.id) }
    if !saved.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("Account setup").font(.headline).accessibilityAddTraits(.isHeader)
          Spacer()
          Button("Done") {
            s.recentConnections = []
            s.page = "Overview"
          }
        }
        ForEach(saved) { a in
          let status = s.connection(a)
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              Text(a.name + " · " + a.product).bold()
              status.label
              if let error = s.status(a) {
                Text(error).font(.caption)
              } else if let time = s.current(a).map(\.time).max() {
                Text("Latest reading " + time.formatted()).font(.caption)
              } else if a.automatic && !s.online && !a.local {
                Text("Refresh resumes when online.").font(.caption)
              }
            }
            Spacer()
            if a.enabled && a.automatic && ["Codex", "Claude Code"].contains(a.product)
              && !s.data.accounts.contains(where: { $0.poolSource == nil && $0.linked == a.id })
            {
              Button(a.product == "Codex" ? "Link ChatGPT" : "Link Claude") {
                s.editor = .account(s.sharedDraft(a))
              }
            }
            if !a.automatic {
              Button("Record usage") { s.editor = .reading(Reading(account: a.id)) }
                .accessibilityLabel("Record usage for " + a.name)
            }
            Button("Edit") { s.editor = .account(a) }.accessibilityLabel(
              "Edit " + a.name + " on " + a.product)
          }
        }
        HStack {
          Button("Manage accounts") {
            s.page = "All Accounts"
            s.recentConnections = []
          }
          Button("Add another account") {
            s.adding = true
            s.recentConnections = []
          }
        }.buttonStyle(.link)
      }.panel()
    }
  }
}

struct ProviderPicker: View {
  let s: Store
  @State private var query = ""
  @State private var automaticOnly = false
  @FocusState private var searching: Bool
  var body: some View {
    @Bindable var s = s
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let products = Product.catalog.filter { p in
      (!automaticOnly || p.automatic)
        && (term.isEmpty || (p.company + " " + p.id).localizedCaseInsensitiveContains(term))
    }
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Button {
          searching = true
        } label: {
          Image(systemName: "magnifyingglass")
        }
        .buttonStyle(.plain).keyboardShortcut("f").accessibilityLabel("Find a provider")
        TextField("Find a provider or product", text: $query).textFieldStyle(.roundedBorder)
          .focused($searching).onExitCommand {
            if query.isEmpty { searching = false } else { query = "" }
          }
          .onAppear { searching = !s.reviewLogins }.accessibilityIdentifier("serviceSearch")
        if !query.isEmpty {
          Button {
            query = ""
            searching = true
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .buttonStyle(.plain).accessibilityLabel("Clear service search")
        }
        Toggle("Automatic only", isOn: $automaticOnly)
      }
      if !s.demo && term.isEmpty {
        DisclosureGroup("Logins and CLI tools", isExpanded: $s.reviewLogins) {
          Connections(s: s).padding(.top, 8)
        }
      }
      HStack {
        Text(
          term.isEmpty && !automaticOnly
            ? "All services"
            : products.count == 1 ? "1 matching service" : "\(products.count) matching services"
        ).font(.title3.bold()).accessibilityAddTraits(.isHeader)
        Spacer()
        Button("Set up manually") { s.editor = .account(Account()) }.buttonStyle(.link)
      }
      if products.isEmpty {
        ContentUnavailableView {
          Label("No matching services", systemImage: "magnifyingglass")
        } actions: {
          Button("Show all services") {
            query = ""
            automaticOnly = false
            searching = true
          }
        }
      }
      LazyVStack(spacing: 0) {
        ForEach(products) { p in
          let existing = s.data.accounts.filter { $0.product == p.id }
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              Text(p.id).font(.headline).accessibilityAddTraits(.isHeader)
              Text(p.company + " · " + p.connection).font(.caption).foregroundStyle(.secondary)
              if !existing.isEmpty {
                Text("Saved · " + existing.map(\.name).joined(separator: ", ")).font(.caption)
                  .lineLimit(2)
              }
            }
            Spacer()
            Button(existing.isEmpty ? "Add" : "Add another") {
              Connections(s: s).openProduct(p.id)
            }.accessibilityLabel((existing.isEmpty ? "Add " : "Add another ") + p.id + " account")
          }.padding(.vertical, 12)
          Divider()
        }
      }
    }
  }
}
