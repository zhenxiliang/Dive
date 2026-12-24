// 只做一件事：保管 DeepSeek 密钥，并且只交给用同一张证书签名的 Dive。
// 钥匙串按程序指纹放行，所以这个文件编译一次后就不再重编，Dive 更新时不会再弹窗。
import CryptoKit
import Foundation
import Security

let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.dive.agent", kSecAttrAccount as String: "deepseek"]

func callerIsDive() -> Bool {
    var me: SecCode?, mine: SecStaticCode?, info: CFDictionary?
    guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
          SecCodeCopySigningInformation(mine, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let certs = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certs.first else { return false }
    let hash = Insecure.SHA1.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
    var req: SecRequirement?, parent: SecCode?
    guard SecRequirementCreateWithString("identifier \"local.dive.agent\" and certificate leaf = H\"\(hash)\"" as CFString, [], &req) == errSecSuccess,
          SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid as String: getppid()] as CFDictionary, [], &parent) == errSecSuccess, let parent else { return false }
    return SecCodeCheckValidity(parent, [], req) == errSecSuccess
}

guard callerIsDive() else { exit(77) }
switch CommandLine.arguments.dropFirst().first {
case "load":
    var q = base, out: CFTypeRef?
    q[kSecReturnData as String] = true
    let r = SecItemCopyMatching(q as CFDictionary, &out)
    guard r == errSecSuccess, let d = out as? Data else { exit(r == errSecItemNotFound ? 2 : 3) }
    FileHandle.standardOutput.write(d)
case "save":
    let d = FileHandle.standardInput.readDataToEndOfFile()
    guard !d.isEmpty else { exit(4) }
    SecItemDelete(base as CFDictionary)
    var q = base
    q[kSecValueData as String] = d
    exit(SecItemAdd(q as CFDictionary, nil) == errSecSuccess ? 0 : 5)
case "clear": SecItemDelete(base as CFDictionary)
default: exit(64)
}
