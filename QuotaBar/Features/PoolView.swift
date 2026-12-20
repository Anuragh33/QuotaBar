import SwiftUI

struct PoolView: View {
  let s: Store
  @State var source: UUID?
  @State var member: UUID?
  @State var model: String?
  var body: some View {
    let owners = s.data.accounts.filter { $0.linked == nil }
    let chosen = owners.first { $0.id == source }
    let members = owners.filter { candidate in
      !candidate.automatic && candidate.id != source
        && !s.data.accounts.contains { $0.linked == candidate.id }
    }
    Text(
      "Link manual profiles that use the same allowance. Only the source records usage, sends quota alerts and counts toward totals. Existing history stays with each profile."
    ).foregroundStyle(.secondary)
    VStack(alignment: .leading, spacing: 12) {
      Picker("Quota source", selection: $source) {
        Text("Select a profile").tag(UUID?.none)
        ForEach(owners) { a in Text(a.name + " · " + a.product).tag(Optional(a.id)) }
      }.onChange(of: source) {
        model = nil
        member = nil
      }
      if let chosen {
        let quotas = s.current(chosen).filter { $0.limit != nil }
        let models = Set(quotas.map(\.model).filter { !$0.isEmpty }).sorted()
        if quotas.isEmpty {
          Text("Waiting for a reading with a limit on the source.").font(.caption)
        }
        if !models.isEmpty {
          Picker("Model", selection: $model) {
            Text("All models and windows").tag(String?.none)
            ForEach(models, id: \.self) { Text($0).tag(Optional($0)) }
          }
        }
        Picker("Member", selection: $member) {
          Text("Select a manual profile").tag(UUID?.none)
          ForEach(members) { a in Text(a.name + " · " + a.product).tag(Optional(a.id)) }
        }
        ShareQuotaButton(s: s, source: chosen, members: members, member: $member, model: model)
      }
    }.panel()
    ForEach(owners) { a in
      let linked = s.data.accounts.filter { $0.poolSource == a.id }
      if !linked.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          Text(a.name + " · " + a.product).font(.headline)
          ForEach(s.current(a).filter { $0.limit != nil }) { row in
            Text(row.series + " · " + row.summary)
          }
          ForEach(linked) { b in
            HStack {
              Text(b.name + " · " + (b.poolModel ?? "All models"))
              Spacer()
              Button("Unlink") {
                var copy = b
                copy.poolSource = nil
                copy.poolModel = nil
                s.attempt { try s.save(copy, key: "") }
              }
            }
          }
        }.panel()
      }
    }
  }
}

struct ShareQuotaButton: View {
  let s: Store, source: Account, members: [Account]
  @Binding var member: UUID?
  let model: String?
  var body: some View {
    Button("Share quota") {
      guard var profile = members.first(where: { $0.id == member }) else { return }
      profile.poolSource = source.id
      profile.poolModel = model
      profile.sharedAccount = nil
      profile.sourceMode = nil
      s.attempt {
        try s.save(profile, key: "")
        member = nil
      }
    }.disabled(!members.contains { $0.id == member }).buttonStyle(.borderedProminent)
  }
}
