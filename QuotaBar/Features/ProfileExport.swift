import Foundation

enum ReportKind: String, CaseIterable {
  case usage = "Usage"
  case profiles = "Accounts"
}

struct ProfileExport {
  let columns: [String]
  let rows: [[String]]
  init(_ archive: Archive, product: String, account: UUID?) {
    let selected = archive.accounts.filter {
      (product.isEmpty || $0.product == product) && (account == nil || $0.id == account)
    }
    columns = [
      "id", "product", "name", "group", "color", "tier", "shared_account", "automatic",
      "enabled", "pinned", "interval_minutes", "alerts", "thresholds",
    ]
    rows = selected.map { a in
      [
        a.id.uuidString, a.product, a.name, a.group, a.color, a.tier,
        a.linked?.uuidString ?? "", String(a.automatic), String(a.enabled), String(a.pinned),
        String(a.interval), String(a.alerts), a.thresholds,
      ]
    }
  }
  func data(csv: Bool) throws -> Data {
    if csv {
      let lines = ([columns] + rows).map { $0.map(ExportManager.cell).joined(separator: ",") }
      return Data(lines.joined(separator: "\r\n").utf8)
    }
    return try JSONEncoder().encode(rows.map { Dictionary(uniqueKeysWithValues: zip(columns, $0)) })
  }
}
