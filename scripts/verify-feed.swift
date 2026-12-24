// Checks that an update feed was signed with Pocket's key, then cuts off everything after the signed part.
// Usage: swift scripts/verify-feed.swift <appcast.xml> <public key>
import CryptoKit
import Foundation

let file = URL(filePath: CommandLine.arguments[1])
let feed = try Data(contentsOf: file)

// Sparkle ends a signed feed with a comment holding the signature and the length of what it covers.
let ending = #/<!-- sparkle-signatures:\nedSignature: (\S+)\nlength: (\d+)\n-->\s*$/#
guard let key = Data(base64Encoded: CommandLine.arguments[2]),
      let match = try ending.firstMatch(in: String(decoding: feed, as: UTF8.self)),
      let signature = Data(base64Encoded: String(match.1)), let length = Int(match.2), length <= feed.count,
      try Curve25519.Signing.PublicKey(rawRepresentation: key).isValidSignature(signature, for: feed.prefix(length))
else { exit(1) }
try feed.prefix(length).write(to: file)
