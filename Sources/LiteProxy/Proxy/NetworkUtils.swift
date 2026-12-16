import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation

enum NetworkUtils {
    /// 获取本机局域网 IPv4 地址，优先返回 Wi-Fi (en0/en1) 与私有网段地址
    static func getLANIPAddresses() -> [String] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return ["127.0.0.1"]
        }
        defer { freeifaddrs(ifaddr) }

        struct Candidate {
            let interface: String
            let ip: String
            let score: Int
        }

        var candidates: [Candidate] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let current = pointer {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && !isLoopback, let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let result = getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if result == 0 {
                    let ip = String(cString: hostname)
                    let name = String(cString: interface.ifa_name)
                    if !ip.hasPrefix("169.254.") {
                        var score = 0
                        if name == "en0" { score += 100 }
                        else if name == "en1" { score += 80 }
                        else if name.hasPrefix("en") { score += 50 }
                        if isPrivateIPv4(ip) { score += 40 }
                        candidates.append(Candidate(interface: name, ip: ip, score: score))
                    }
                }
            }
            pointer = interface.ifa_next
        }

        let sorted = candidates
            .sorted { $0.score > $1.score }
            .map(\.ip)

        var seen = Set<String>()
        let unique = sorted.filter { seen.insert($0).inserted }
        return unique.isEmpty ? ["127.0.0.1"] : unique
    }

    static func primaryLANIP() -> String {
        getLANIPAddresses().first ?? "127.0.0.1"
    }

    static func isPrivateIPv4(_ ip: String) -> Bool {
        if ip.hasPrefix("192.168.") || ip.hasPrefix("10.") {
            return true
        }
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 && parts[0] == 172 && (16...31).contains(parts[1]) {
            return true
        }
        return false
    }

    /// 生成高清无插值模糊的二维码 NSImage
    static func generateQRCode(from string: String, dimension: CGFloat = 220) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let extent = outputImage.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }

        let scale = max(1, floor(dimension / extent.width))
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }

        return NSImage(cgImage: cgImage, size: NSSize(width: dimension, height: dimension))
    }
}
