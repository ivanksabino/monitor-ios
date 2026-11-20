import CryptoKit
import Foundation
import Security

/// Hash SHA-256 (base64) do SubjectPublicKeyInfo, o mesmo valor de
/// `openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64`.
///
/// O `Security` só exporta a chave crua (PKCS#1 no RSA, ponto X9.63 no EC); este tipo
/// remonta o SPKI em DER antes de calcular o hash.
public enum SPKIHash {
    public static func sha256Base64(of certificate: SecCertificate) -> String? {
        guard let key = SecCertificateCopyKey(certificate) else { return nil }
        return sha256Base64(of: key)
    }

    public static func sha256Base64(of key: SecKey) -> String? {
        guard let spki = subjectPublicKeyInfo(of: key) else { return nil }
        return Data(SHA256.hash(data: spki)).base64EncodedString()
    }

    /// SubjectPublicKeyInfo em DER (RSA e EC P-256/P-384/P-521).
    static func subjectPublicKeyInfo(of key: SecKey) -> Data? {
        guard let attributes = SecKeyCopyAttributes(key) as? [CFString: Any],
              let type = attributes[kSecAttrKeyType] as? String,
              let bits = attributes[kSecAttrKeySizeInBits] as? Int,
              let raw = SecKeyCopyExternalRepresentation(key, nil) as Data?
        else { return nil }

        let algorithm: Data
        if type == (kSecAttrKeyTypeRSA as String) {
            algorithm = DER.sequence(DER.oid(OID.rsaEncryption) + DER.null)
        } else if type == (kSecAttrKeyTypeECSECPrimeRandom as String), let curve = OID.curve(bits: bits) {
            algorithm = DER.sequence(DER.oid(OID.ecPublicKey) + DER.oid(curve))
        } else {
            return nil
        }
        return DER.sequence(algorithm + DER.bitString(raw))
    }

    private enum OID {
        static let rsaEncryption: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]
        static let ecPublicKey: [UInt8] = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]

        static func curve(bits: Int) -> [UInt8]? {
            switch bits {
            case 256: [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]   // prime256v1
            case 384: [0x2B, 0x81, 0x04, 0x00, 0x22]                     // secp384r1
            case 521: [0x2B, 0x81, 0x04, 0x00, 0x23]                     // secp521r1
            default: nil
            }
        }
    }

    /// Codificador DER mínimo (só o que o SPKI usa).
    enum DER {
        static func sequence(_ content: Data) -> Data { tlv(0x30, content) }
        static func oid(_ bytes: [UInt8]) -> Data { tlv(0x06, Data(bytes)) }
        static var null: Data { Data([0x05, 0x00]) }
        static func bitString(_ content: Data) -> Data { tlv(0x03, Data([0x00]) + content) }

        static func tlv(_ tag: UInt8, _ content: Data) -> Data {
            Data([tag]) + length(content.count) + content
        }

        static func length(_ count: Int) -> Data {
            if count < 0x80 { return Data([UInt8(count)]) }
            var bytes: [UInt8] = []
            var value = count
            while value > 0 {
                bytes.insert(UInt8(value & 0xFF), at: 0)
                value >>= 8
            }
            return Data([0x80 | UInt8(bytes.count)] + bytes)
        }
    }
}
