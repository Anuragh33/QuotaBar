import CommonCrypto
import CryptoKit
import Foundation
import Security

enum Backup {
  // Version 1 fixes the algorithm and work factor. Authenticate the entire header.
  static let magic = Data("QBAR01".utf8)
  static let ceiling = 256 * 1024 * 1024
  static func key(_ password: String, salt: Data) throws -> SymmetricKey {
    let pass = Array(password.precomposedStringWithCanonicalMapping.utf8)
    guard !pass.isEmpty else { throw Failure("Enter the backup password.") }
    var bytes = [UInt8](repeating: 0, count: 32)
    defer { bytes.withUnsafeMutableBytes { _ = memset_s($0.baseAddress!, $0.count, 0, $0.count) } }
    let status = pass.withUnsafeBytes { p in
      salt.withUnsafeBytes { s in
        CCKeyDerivationPBKDF(
          CCPBKDFAlgorithm(kCCPBKDF2), p.baseAddress?.assumingMemoryBound(to: CChar.self), p.count,
          s.baseAddress?.assumingMemoryBound(to: UInt8.self), s.count,
          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600000, &bytes, 32)
      }
    }
    guard status == kCCSuccess else { throw Failure("Could not prepare the backup key.") }
    return SymmetricKey(data: bytes)
  }
  static func encrypted(_ state: Archive, password: String) throws -> Data {
    guard password.count >= 12 else { throw Failure("Use at least 12 characters.") }
    try state.validate()
    let data = try JSONEncoder().encode(state)
    guard data.count <= ceiling - 50 else {
      throw Failure("Backup exceeds the 256 MiB size limit.")
    }
    var salt = Data(count: 16)
    let result = salt.withUnsafeMutableBytes {
      SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!)
    }
    guard result == errSecSuccess else { throw Failure("Could not obtain secure random bytes.") }
    let header = magic + salt
    let sealed = try AES.GCM.seal(data, using: key(password, salt: salt), authenticating: header)
    guard let combined = sealed.combined else { throw Failure("Unable to encrypt the backup.") }
    return header + combined
  }
  static func restored(_ bytes: Data, password: String?) throws -> Archive {
    guard bytes.count <= ceiling else { throw Failure("Backup exceeds the 256 MiB size limit.") }
    let plain: Data
    if let password {
      guard bytes.count > 50, bytes.starts(with: magic) else {
        throw Failure("Invalid or unsupported encrypted backup.")
      }
      let header = Data(bytes.prefix(22))
      do {
        let box = try AES.GCM.SealedBox(combined: bytes.dropFirst(22))
        plain = try AES.GCM.open(
          box, using: key(password, salt: Data(header.suffix(16))), authenticating: header)
      } catch { throw Failure("Incorrect password or damaged backup.") }
    } else {
      guard !bytes.starts(with: magic) else {
        throw Failure("An encrypted backup needs its password.")
      }
      plain = bytes
    }
    guard let state = try? JSONDecoder().decode(Archive.self, from: plain) else {
      throw Failure("Invalid backup file.")
    }
    return try prepared(state)
  }
  static func prepared(_ input: Archive) throws -> Archive {
    var state = input
    try state.validate()
    let profiles = Dictionary(uniqueKeysWithValues: state.accounts.map { ($0.id, $0) })
    for i in state.accounts.indices {
      let a = state.accounts[i]
      if let source = a.linked, a.poolSource == nil {
        guard let owner = profiles[source], owner.product == a.shareProduct, owner.automatic else {
          throw Failure("Invalid shared profile reference.")
        }
      }
      if let mode = a.sourceMode, mode.product != a.product {
        throw Failure("Invalid monitoring source.")
      }
      state.accounts[i].enabled = false
      state.accounts[i].hookFolder = nil
      if state.accounts[i].screenshot || state.accounts[i].usesCodex {
        state.accounts[i].endpoint = ""
      }
      if state.accounts[i].product == "Ollama Local" {
        _ = try Ollama.base(state.accounts[i].endpoint)
      }
    }
    state.history.sort { $0.time > $1.time }
    return state
  }
  static func read(_ url: URL, password: String?) throws -> Archive {
    let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard attrs.isRegularFile == true, (attrs.fileSize ?? Int.max) <= ceiling else {
      throw Failure("Choose a regular backup file no larger than 256 MiB.")
    }
    return try restored(Data(contentsOf: url), password: password)
  }
}
