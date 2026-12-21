import Darwin
import Foundation

/// Validates outbound extension HTTP URLs to mitigate SSRF and local network access.
public struct URLValidator: Sendable {
    public let allowInsecureHTTP: Bool
    public let resolveDNS: Bool

    public init(allowInsecureHTTP: Bool = false, resolveDNS: Bool = true) {
        self.allowInsecureHTTP = allowInsecureHTTP
        self.resolveDNS = resolveDNS
    }

    public func validate(_ urlString: String) throws -> URL {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            throw RuntimeError.networkBlocked(reason: "Malformed URL: '\(trimmed)'.")
        }
        try validate(url)
        return url
    }

    public func validate(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased() else {
            throw RuntimeError.networkBlocked(reason: "URL is missing a scheme.")
        }

        switch scheme {
        case "https":
            break
        case "http":
            guard allowInsecureHTTP else {
                throw RuntimeError.networkBlocked(reason: "Insecure HTTP is blocked for this source.")
            }
        default:
            throw RuntimeError.networkBlocked(reason: "Scheme '\(scheme)' is not allowed.")
        }

        guard let rawHost = url.host(percentEncoded: false), !rawHost.isEmpty else {
            throw RuntimeError.networkBlocked(reason: "URL is missing a host.")
        }

        let host = normalizeHost(rawHost)
        if host.isEmpty {
            throw RuntimeError.networkBlocked(reason: "URL host is empty.")
        }

        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") {
            throw RuntimeError.networkBlocked(reason: "Local hostname '\(host)' is blocked.")
        }

        // Check IPv4 and IPv6 literals directly before DNS lookup.
        if let ipv4 = parseIPv4(host) {
            if isBlockedIPv4(ipv4) {
                throw RuntimeError.networkBlocked(reason: "Private or reserved IPv4 address '\(host)' is blocked.")
            }
            return
        }

        if let ipv6 = parseIPv6(host) {
            if isBlockedIPv6(ipv6) {
                throw RuntimeError.networkBlocked(reason: "Private or reserved IPv6 address '\(host)' is blocked.")
            }
            return
        }

        if resolveDNS {
            try validateResolvedAddresses(for: host)
        }
    }

    private func normalizeHost(_ raw: String) -> String {
        var host = raw.lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host.removeFirst()
            host.removeLast()
        }
        while host.hasSuffix(".") {
            host.removeLast()
        }
        return host
    }

    private func parseIPv4(_ host: String) -> UInt32? {
        var addr = in_addr()
        if inet_pton(AF_INET, host, &addr) == 1 {
            return UInt32(bigEndian: addr.s_addr)
        }
        // Fallback for non-canonical IPv4 literals (e.g. decimal integer or shorthand 127.1).
        var atonAddr = in_addr()
        if inet_aton(host, &atonAddr) == 1 {
            return UInt32(bigEndian: atonAddr.s_addr)
        }
        return nil
    }

    private func parseIPv6(_ host: String) -> [UInt8]? {
        // Strip zone identifier (e.g. fe80::1%en0) if present.
        let cleanHost = host.split(separator: "%", maxSplits: 1).first.map(String.init) ?? host
        var addr = in6_addr()
        guard inet_pton(AF_INET6, cleanHost, &addr) == 1 else {
            return nil
        }
        return withUnsafeBytes(of: &addr) { Array($0) }
    }

    private func isBlockedIPv4(_ ip: UInt32) -> Bool {
        // 0.0.0.0/8
        if (ip & 0xFF00_0000) == 0x0000_0000 { return true }
        // 10.0.0.0/8
        if (ip & 0xFF00_0000) == 0x0A00_0000 { return true }
        // 100.64.0.0/10 (CGNAT)
        if (ip & 0xFFC0_0000) == 0x6440_0000 { return true }
        // 127.0.0.0/8 (Loopback)
        if (ip & 0xFF00_0000) == 0x7F00_0000 { return true }
        // 169.254.0.0/16 (Link-local / cloud metadata)
        if (ip & 0xFFFF_0000) == 0xA9FE_0000 { return true }
        // 172.16.0.0/12 (RFC1918)
        if (ip & 0xFFF0_0000) == 0xAC10_0000 { return true }
        // 192.168.0.0/16 (RFC1918)
        if (ip & 0xFFFF_0000) == 0xC0A8_0000 { return true }
        // 224.0.0.0/4 (Multicast)
        if (ip & 0xF000_0000) == 0xE000_0000 { return true }
        // 240.0.0.0/4 (Reserved / Broadcast)
        if (ip & 0xF000_0000) == 0xF000_0000 { return true }
        return false
    }

    private func isBlockedIPv6(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 16 else { return true }
        // :: (unspecified)
        if bytes.allSatisfy({ $0 == 0 }) { return true }
        // ::1 (loopback)
        if bytes[0..<15].allSatisfy({ $0 == 0 }) && bytes[15] == 1 { return true }
        // fc00::/7 (unique local)
        if (bytes[0] & 0xFE) == 0xFC { return true }
        // fe80::/10 (link-local)
        if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return true }
        // ff00::/8 (multicast)
        if bytes[0] == 0xFF { return true }
        // ::ffff:0:0/96 (IPv4-mapped IPv6)
        if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF {
            let ipv4 = (UInt32(bytes[12]) << 24)
                | (UInt32(bytes[13]) << 16)
                | (UInt32(bytes[14]) << 8)
                | UInt32(bytes[15])
            return isBlockedIPv4(ipv4)
        }
        return false
    }

    private func validateResolvedAddresses(for host: String) throws {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM

        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let head = result else {
            // Let URLSession surface normal network/DNS resolution errors.
            return
        }
        defer { freeaddrinfo(head) }

        var current: UnsafeMutablePointer<addrinfo>? = head
        while let info = current {
            defer { current = info.pointee.ai_next }
            guard let sockaddr = info.pointee.ai_addr else { continue }

            switch Int32(sockaddr.pointee.sa_family) {
            case AF_INET:
                let ipv4Addr = sockaddr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
                }
                if isBlockedIPv4(ipv4Addr) {
                    throw RuntimeError.networkBlocked(reason: "Host '\(host)' resolves to a blocked IPv4 address.")
                }
            case AF_INET6:
                let bytes = sockaddr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { ptr in
                    var addr = ptr.pointee.sin6_addr
                    return withUnsafeBytes(of: &addr) { Array($0) }
                }
                if isBlockedIPv6(bytes) {
                    throw RuntimeError.networkBlocked(reason: "Host '\(host)' resolves to a blocked IPv6 address.")
                }
            default:
                continue
            }
        }
    }
}
