import Crypto
import Darwin
import Foundation
import NIOSSL
import Security
import SwiftASN1
import X509

final class CertificateManager: @unchecked Sendable {
    static let shared = CertificateManager()

    let appSupportDirectory: URL
    let caCertPEMURL: URL
    let caKeyPEMURL: URL
    let caCertDERURL: URL

    private let caCertificate: Certificate
    private let caPrivateKey: Certificate.PrivateKey
    private let caNIOSSL: NIOSSLCertificate
    let caDERData: Data
    let caPEMData: Data

    private let cacheLock = NSLock()
    private var contextCache: [String: NIOSSLContext] = [:]

    private init() {
        let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = baseDir.appendingPathComponent("LiteProxy", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        self.appSupportDirectory = dir
        self.caCertPEMURL = dir.appendingPathComponent("ca_cert.pem")
        self.caKeyPEMURL = dir.appendingPathComponent("ca_key.pem")
        self.caCertDERURL = dir.appendingPathComponent("LiteProxy_Root_CA.cer")

        do {
            let loaded = try Self.loadOrCreateCA(
                certPEMURL: caCertPEMURL,
                keyPEMURL: caKeyPEMURL,
                certDERURL: caCertDERURL
            )
            self.caCertificate = loaded.cert
            self.caPrivateKey = loaded.key
            self.caDERData = loaded.derData
            self.caPEMData = loaded.pemData
            self.caNIOSSL = try NIOSSLCertificate(bytes: [UInt8](loaded.derData), format: .der)
        } catch {
            fatalError("LiteProxy 无法初始化根证书: \(error)")
        }
    }

    private static func loadOrCreateCA(
        certPEMURL: URL,
        keyPEMURL: URL,
        certDERURL: URL
    ) throws -> (cert: Certificate, key: Certificate.PrivateKey, derData: Data, pemData: Data) {
        if let certPEM = try? String(contentsOf: certPEMURL, encoding: .utf8),
           let keyPEM = try? String(contentsOf: keyPEMURL, encoding: .utf8) {
            let p256Key = try P256.Signing.PrivateKey(pemRepresentation: keyPEM)
            let cert = try Certificate(pemEncoded: certPEM)
            let derBytes = try cert.serializeAsPEM().derBytes
            let derData = Data(derBytes)
            if !FileManager.default.fileExists(atPath: certDERURL.path) {
                try? derData.write(to: certDERURL)
            }
            return (cert, Certificate.PrivateKey(p256Key), derData, Data(certPEM.utf8))
        }

        let p256Key = P256.Signing.PrivateKey()
        let privateKey = Certificate.PrivateKey(p256Key)
        let now = Date()
        let notBefore = now.addingTimeInterval(-86_400)
        let notAfter = now.addingTimeInterval(3650 * 86_400)

        let name = try DistinguishedName {
            CommonName("LiteProxy Root CA")
            OrganizationName("LiteProxy Local Dev")
        }

        let extensions = try Certificate.Extensions {
            Critical(BasicConstraints.isCertificateAuthority(maxPathLength: nil))
            Critical(KeyUsage(keyCertSign: true, cRLSign: true))
            SubjectKeyIdentifier(hash: privateKey.publicKey)
        }

        let caCert = try Certificate(
            version: .v3,
            serialNumber: Certificate.SerialNumber(),
            publicKey: privateKey.publicKey,
            notValidBefore: notBefore,
            notValidAfter: notAfter,
            issuer: name,
            subject: name,
            signatureAlgorithm: .ecdsaWithSHA256,
            extensions: extensions,
            issuerPrivateKey: privateKey
        )

        let pemDocument = try caCert.serializeAsPEM()
        let certPEMString = pemDocument.pemString
        let derData = Data(pemDocument.derBytes)
        let keyPEMString = p256Key.pemRepresentation

        try certPEMString.write(to: certPEMURL, atomically: true, encoding: .utf8)
        try keyPEMString.write(to: keyPEMURL, atomically: true, encoding: .utf8)
        try derData.write(to: certDERURL, options: .atomic)

        return (caCert, privateKey, derData, Data(certPEMString.utf8))
    }

    func secCertificate() -> SecCertificate? {
        SecCertificateCreateWithData(nil, caDERData as CFData)
    }

    /// 为指定域名或 IPv4 动态签发叶子证书并缓存 NIOSSLContext
    func sslContext(for rawHost: String) throws -> NIOSSLContext {
        let host = Self.normalizeHost(rawHost)
        cacheLock.lock()
        if let cached = contextCache[host] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let context = try buildLeafSSLContext(for: host)

        cacheLock.lock()
        contextCache[host] = context
        cacheLock.unlock()
        return context
    }

    private func buildLeafSSLContext(for host: String) throws -> NIOSSLContext {
        let p256Key = P256.Signing.PrivateKey()
        let leafKey = Certificate.PrivateKey(p256Key)
        let now = Date()
        let notBefore = now.addingTimeInterval(-3600)
        // iOS 13+ 要求服务端证书有效期 <= 825 天
        let notAfter = now.addingTimeInterval(365 * 86_400)

        let subject = try DistinguishedName {
            CommonName(host)
            OrganizationName("LiteProxy Dynamic Leaf")
        }

        var sanNames: [GeneralName] = []
        var ipv4Addr = in_addr()
        if inet_pton(AF_INET, host, &ipv4Addr) == 1 {
            let ipBytes = withUnsafeBytes(of: &ipv4Addr) { Array($0) }
            sanNames.append(.ipAddress(ASN1OctetString(contentBytes: ipBytes[...])))
            sanNames.append(.dnsName(host))
        } else {
            sanNames.append(.dnsName(host))
        }

        let extensions = try Certificate.Extensions {
            Critical(BasicConstraints.notCertificateAuthority)
            Critical(KeyUsage(digitalSignature: true))
            try ExtendedKeyUsage([.serverAuth])
            SubjectAlternativeNames(sanNames)
            SubjectKeyIdentifier(hash: leafKey.publicKey)
        }

        let leafCert = try Certificate(
            version: .v3,
            serialNumber: Certificate.SerialNumber(),
            publicKey: leafKey.publicKey,
            notValidBefore: notBefore,
            notValidAfter: notAfter,
            issuer: caCertificate.subject,
            subject: subject,
            signatureAlgorithm: .ecdsaWithSHA256,
            extensions: extensions,
            issuerPrivateKey: caPrivateKey
        )

        let leafDER = try leafCert.serializeAsPEM().derBytes
        let nioLeaf = try NIOSSLCertificate(bytes: leafDER, format: .der)
        let keyPEMBytes = Array(p256Key.pemRepresentation.utf8).map { Int8(bitPattern: $0) }
        let nioKey = try NIOSSLPrivateKey(buffer: keyPEMBytes, format: .pem)

        var tlsConfig = TLSConfiguration.makeServerConfiguration(
            certificateChain: [.certificate(nioLeaf), .certificate(caNIOSSL)],
            privateKey: .privateKey(nioKey)
        )
        // 向下游手机强制协商 http/1.1，避免 H2 多路复用帧解析复杂度；上游 URLSession 仍可使用 H2
        tlsConfig.applicationProtocols = ["http/1.1"]

        return try NIOSSLContext(configuration: tlsConfig)
    }

    static func normalizeHost(_ rawHost: String) -> String {
        let trimmed = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") {
            if let end = trimmed.firstIndex(of: "]") {
                return String(trimmed[trimmed.index(after: trimmed.startIndex)..<end])
            }
        }
        if let colon = trimmed.firstIndex(of: ":") {
            return String(trimmed[..<colon])
        }
        return trimmed.isEmpty ? "localhost" : trimmed
    }

    /// 手机访问 http://mitm.it 或 http://<Mac_IP>:<Port> 时展示的证书安装引导页面
    func mobilePortalHTML(proxyHost: String, proxyPort: Int) -> String {
        """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
          <title>LiteProxy 手机证书安装</title>
          <style>
            :root { color-scheme: light dark; }
            body {
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
              margin: 0; padding: 20px; background: #f5f6f8; color: #1d1d1f;
            }
            @media (prefers-color-scheme: dark) {
              body { background: #121214; color: #f5f5f7; }
              .card { background: #1c1c1e !important; border-color: #2c2c2e !important; }
              .step { background: #262629 !important; }
            }
            .wrap { max-width: 520px; margin: 0 auto; }
            .card {
              background: #fff; border: 1px solid #e5e5ea; border-radius: 16px;
              padding: 22px; box-shadow: 0 4px 20px rgba(0,0,0,0.06);
            }
            h1 { font-size: 21px; margin: 0 0 6px; }
            .sub { color: #86868b; font-size: 13px; margin: 0 0 18px; }
            .btn {
              display: block; text-align: center; background: #007aff; color: #fff;
              text-decoration: none; font-weight: 600; font-size: 16px;
              padding: 14px 18px; border-radius: 12px; margin-bottom: 18px;
            }
            .step {
              background: #f2f2f7; border-radius: 10px; padding: 12px 14px; margin-bottom: 12px;
              font-size: 14px; line-height: 1.55;
            }
            .step strong { display: block; margin-bottom: 4px; }
            code {
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              background: rgba(120,120,128,0.16); padding: 2px 6px; border-radius: 5px; font-size: 13px;
            }
          </style>
        </head>
        <body>
          <div class="wrap">
            <div class="card">
              <h1>🔐 LiteProxy 根证书安装</h1>
              <p class="sub">当前代理：<code>\(proxyHost):\(proxyPort)</code> · 仅首次抓包需要安装</p>
              <a class="btn" href="/cert.cer">⬇️ 下载并安装 LiteProxy Root CA</a>

              <div class="step">
                <strong>📱 iOS / iPadOS (3 步完成)</strong>
                1. 点击上方蓝色按钮，在 Safari 弹窗点击「允许」下载描述文件。<br>
                2. 打开 <b>设置 → 已下载描述文件</b>，右上角点击「安装」。<br>
                3. <b>关键一步</b>：打开 <b>设置 → 通用 → 关于本机 → 证书信任设置</b>，开启 <code>LiteProxy Root CA</code> 完全信任开关。
              </div>

              <div class="step">
                <strong>🤖 Android</strong>
                1. 点击上方按钮下载 <code>LiteProxy-Root-CA.cer</code>。<br>
                2. 打开 <b>设置 → 安全 / 加密与凭据 → 安装证书 → CA 证书</b>，选择刚下载的文件完成安装。
              </div>
            </div>
          </div>
        </body>
        </html>
        """
    }
}
