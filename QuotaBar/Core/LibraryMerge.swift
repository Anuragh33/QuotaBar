import Foundation

/// An additive import. Existing local rows and their Keychain references always win.
struct LibraryMerge: Sendable {
  var additions = Archive()
  var accepted = Set<UUID>()
  var conflicts = [String]()
  var matched = 0
  var skipped = 0
  var retainedPlans = 0
  var hasChanges: Bool {
    !additions.accounts.isEmpty || !additions.plans.isEmpty || !additions.history.isEmpty
  }

  init(local: Archive, incoming: Archive) throws {
    try incoming.validate()
    var accounts = Dictionary(uniqueKeysWithValues: local.accounts.map { ($0.id, $0) })
    var ownership = Set(local.accounts.filter { $0.poolSource == nil }.compactMap(\.linked))
    // Resolve source accounts before linked views, regardless of card order.
    for profile in incoming.accounts.sorted(by: { $0.linked == nil && $1.linked != nil }) {
      let id = profile.id
      if let current = accounts[id] {
        guard current.product == profile.product, current.awsRegion == profile.awsRegion,
          current.awsModel == profile.awsModel,
          current.identity == profile.identity,
          current.memberIdentifier == profile.memberIdentifier,
          current.boundOrganization == profile.boundOrganization,
          (current.boundEmail ?? "").caseInsensitiveCompare(profile.boundEmail ?? "")
            == .orderedSame,
          current.sharedAccount == profile.sharedAccount, current.poolSource == profile.poolSource,
          current.poolModel == profile.poolModel,
          current.sourceMode == profile.sourceMode
        else {
          conflicts.append(profile.name + " · different identity or source")
          continue
        }
        matched += 1
      } else {
        let identifier = profile.identity.trimmingCharacters(in: .whitespacesAndNewlines)
        let duplicate = accounts.values.contains { a in
          guard a.product == profile.product else { return false }
          if ["Azure OpenAI", "Hugging Face"].contains(profile.product), !identifier.isEmpty,
            identifier.lowercased() == a.identity.lowercased()
          {
            return true
          }
          if profile.product == "OpenCode" && profile.automatic && a.automatic { return true }
          if profile.product == "AWS Bedrock"
            && (profile.awsModel != a.awsModel || profile.awsRegion != a.awsRegion)
          {
            return false
          }
          if let member = profile.billingMember, !member.isEmpty, a.billingMember == member {
            return true
          }
          if !identifier.isEmpty
            && a.identity.trimmingCharacters(in: .whitespacesAndNewlines) == identifier
          {
            return true
          }
          if let email = profile.boundEmail, !email.isEmpty,
            email.caseInsensitiveCompare(a.boundEmail ?? "") == .orderedSame
          {
            return profile.product == "Antigravity"
              || (profile.boundOrganization != nil
                && profile.boundOrganization == a.boundOrganization)
          }
          return false
        }
        guard !duplicate else {
          conflicts.append(profile.name + " · identifier already in use")
          continue
        }
        if let source = profile.poolSource {
          guard accepted.contains(source), let owner = accounts[source], owner.linked == nil else {
            conflicts.append(profile.name + " · quota pool unavailable")
            continue
          }
        } else if let owner = profile.linked {
          guard accepted.contains(owner), accounts[owner]?.automatic == true,
            accounts[owner]?.product == profile.shareProduct, ownership.insert(owner).inserted
          else {
            conflicts.append(profile.name + " · shared source unavailable or already linked")
            continue
          }
        }
        var paused = profile
        paused.enabled = false
        paused.hookFolder = nil
        if paused.screenshot || paused.usesCodex { paused.endpoint = "" }
        accounts[id] = paused
      }
      accepted.insert(id)
    }
    let existing = Set(local.accounts.map(\.id))
    additions.accounts = incoming.accounts.compactMap {
      accepted.contains($0.id) && !existing.contains($0.id) ? accounts[$0.id] : nil
    }
    let plans = Set(local.plans.map(\.id))
    let importedLinks = Set(additions.accounts.compactMap(\.plan))
    let referenced = Set(incoming.accounts.compactMap(\.plan))
    for p in incoming.plans {
      if plans.contains(p.id) {
        retainedPlans += 1
        continue
      }
      if !referenced.contains(p.id) || importedLinks.contains(p.id) {
        additions.plans.append(p)
      } else {
        conflicts.append(p.name + " · no new linked profile")
      }
    }
    let known = Set(local.history.map(\.id))
    additions.history = incoming.history.filter {
      accepted.contains($0.account) && !known.contains($0.id)
    }
    skipped = incoming.history.count - additions.history.count
  }
  func sameChanges(as other: LibraryMerge) -> Bool {
    additions.accounts == other.additions.accounts
      && additions.plans.map(\.id) == other.additions.plans.map(\.id)
      && additions.history.map(\.id) == other.additions.history.map(\.id)
      && conflicts == other.conflicts
  }
}

extension Store {
  func merge(_ incoming: Archive, reviewed: LibraryMerge) throws {
    let local = try paged ? db?.load() ?? data : data
    let plan = try LibraryMerge(local: local, incoming: incoming)
    guard plan.sameChanges(as: reviewed) else {
      throw Failure("The library changed. Close the preview and review this backup again.")
    }
    guard plan.hasChanges else { return }
    var combined = data
    combined.accounts += plan.additions.accounts
    combined.plans += plan.additions.plans
    combined.history += plan.additions.history
    try combined.validate()
    try commit(combined, append: plan.additions.history)
  }
}
