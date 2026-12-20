import CryptoKit
import Foundation

func require(_ valid: Bool, _ message: String) {
  guard valid else {
    print(message)
    exit(1)
  }
}

let args = CommandLine.arguments
require(args.count == 5, "Expected output directory, repository, tag and DMG signature")
let folder = URL(fileURLWithPath: args[1])
let repo = args[2]
let tag = args[3]
let signature = args[4]
let base = "https://github.com/\(repo)/releases"
let plist = folder.appendingPathComponent("QuotaBar.app/Contents/Info.plist")
guard let info = NSDictionary(contentsOf: plist),
  let numericVersion = info["CFBundleShortVersionString"] as? String,
  let build = info["CFBundleVersion"] as? String,
  let minimum = info["LSMinimumSystemVersion"] as? String,
  let key = info["SUPublicEDKey"] as? String,
  let publicData = Data(base64Encoded: key),
  let signed = Data(base64Encoded: signature)
else {
  print("Missing release metadata or invalid signature encoding")
  exit(1)
}
let suffix = info["QBReleaseSuffix"] as? String ?? ""
let version = numericVersion + suffix
let channel = suffix.isEmpty ? "" : "<sparkle:channel>beta</sparkle:channel>"
require(
  repo.wholeMatch(of: /[A-Za-z0-9-]+\/[A-Za-z0-9_.-]+/) != nil
    && (suffix.isEmpty || suffix.wholeMatch(of: /-rc\.[1-9][0-9]*/) != nil)
    && numericVersion.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil && tag == "v\(version)"
    && build.wholeMatch(of: /[1-9][0-9]*/) != nil
    && minimum.wholeMatch(of: /[0-9]+(\.[0-9]+){1,2}/) != nil
    && info["SUFeedURL"] as? String == "\(base)/latest/download/appcast.xml",
  "Check tag, repository and embedded update settings")
let image = try Data(
  contentsOf: folder.appendingPathComponent("QuotaBar.dmg"), options: .mappedIfSafe)
let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicData)
require(!image.isEmpty && publicKey.isValidSignature(signed, for: image), "Invalid DMG signature")
let xml = """
  <?xml version="1.0" encoding="utf-8"?>
  <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
      <title>QuotaBar</title>
      <item>
        <title>QuotaBar \(version)</title>
        \(channel)
        <sparkle:version>\(build)</sparkle:version>
        <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>
        <sparkle:minimumSystemVersion>\(minimum)</sparkle:minimumSystemVersion>
        <enclosure url="\(base)/download/\(tag)/QuotaBar.dmg" length="\(image.count)" type="application/octet-stream" sparkle:edSignature="\(signature)"/>
      </item>
    </channel>
  </rss>
  """
try xml.write(to: folder.appendingPathComponent("appcast.xml"), atomically: true, encoding: .utf8)
