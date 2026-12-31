// Checks an update the way an installed Nab will, with the public key inside the app:
// swift verify-signature.swift <app> <zip> <signature file>
import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("verify-signature: \(message)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 4 else { fail("needs an app, a zip and a signature file") }

let info = NSDictionary(contentsOfFile: arguments[1] + "/Contents/Info.plist")
guard let text = info?["SUPublicEDKey"] as? String,
      let keyData = Data(base64Encoded: text),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
else { fail("the app has no usable SUPublicEDKey") }

let zip = try Data(contentsOf: URL(filePath: arguments[2]))
let signatureText = try String(contentsOfFile: arguments[3], encoding: .utf8)
guard let signature = Data(base64Encoded: signatureText.trimmingCharacters(in: .whitespacesAndNewlines))
else { fail("the signature is not base64") }

guard key.isValidSignature(signature, for: zip) else { fail("installed apps would reject this update") }
print("Installed apps will accept this update.")
