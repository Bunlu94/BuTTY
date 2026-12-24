import Foundation
import CryptoKit

// Check against the public key actually shipped in the application, not just
// the key selected on the release machine.
guard CommandLine.arguments.count == 4,
      let keyBytes = Data(base64Encoded: CommandLine.arguments[1]),
      let signature = Data(base64Encoded: CommandLine.arguments[2]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes),
      let archive = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])),
      key.isValidSignature(signature, for: archive) else {
    fputs("Archive signature does not match BuTTY's embedded public key.\n", stderr)
    exit(1)
}
print("PASS signed update matches the app's public key")
