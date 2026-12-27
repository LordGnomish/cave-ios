import Foundation

// MARK: - Policy constants

/// Owner-provisioned DNS names. Exact, case-sensitive: no trailing dot,
/// no subdomains, no alternative spellings.
private let allowedDNSHosts: Set<String> = ["cave.home.arpa", "cave.local"]

/// The single fixed path this client requests. Never taken from input.
private let snapshotPath = "/v1/room-snapshot"

// MARK: - Errors

enum OriginError: Error, Equatable, Sendable {
    case emptyInput
    case oversized
    case nonPrintableASCII      // whitespace, controls, DEL, any non-ASCII
    case invalidScheme          // anything but exactly "https://"
    case userinfoNotAllowed     // '@' anywhere after the scheme
    case malformedAuthority     // empty host, bad port syntax, '%', '[', ']', '\'
    case nonDefaultPort         // port present and not exactly "443"
    case hostNotAllowed         // not an allowed DNS name, not RFC1918 IPv4
    case fragmentNotAllowed
    case queryNotAllowed
    case pathNotAllowed         // origin path must be "" or exactly "/"
    case parserDisagreement     // URLComponents disagrees with lexical result
    case constructionFailed
}

// MARK: - Result

enum OriginHost: Equatable, Sendable {
    case dns(String)    // exactly "cave.home.arpa" or "cave.local"
    case ipv4(String)   // strict dotted-quad inside RFC1918 space

    var rawValue: String {
        switch self {
        case .dns(let h), .ipv4(let h): return h
        }
    }
}

struct RoomSnapshotTarget: Equatable, Sendable {
    let host: OriginHost
    let url: URL        // exactly "https://<host>/v1/room-snapshot"
    fileprivate init(host: OriginHost, url: URL) { self.host = host; self.url = url }
}

// MARK: - Validation + construction (pure, no I/O, no resolution)

/// Validates an owner-provisioned HTTPS origin and returns the one fixed
/// GET URL for the room snapshot. Performs no network I/O and no name
/// resolution; the host string is only ever compared lexically.
func makeRoomSnapshotTarget(origin raw: String) throws(OriginError) -> RoomSnapshotTarget {
    guard raw.utf8.count <= 128 else { throw OriginError.oversized }
    let bytes = Array(raw.utf8)

    // --- Stage 1: strict lexical gate, before any URL parsing. ---
    // URL parsers normalize and accept many alternative spellings of the
    // same resource; those spellings are rejected here, not interpreted.

    guard !bytes.isEmpty else { throw OriginError.emptyInput }

    for b in bytes {
        // Printable ASCII only, space excluded. Kills leading/trailing
        // whitespace, tabs/newlines, DEL, and every non-ASCII trick
        // (IDN homographs, full-width digits, Unicode slash lookalikes).
        guard (0x21...0x7E).contains(b) else { throw OriginError.nonPrintableASCII }
    }

    guard raw.hasPrefix("https://") else { throw OriginError.invalidScheme }
    let rest = raw.dropFirst("https://".count)

    if rest.contains("@") { throw OriginError.userinfoNotAllowed }
    if rest.contains("%") || rest.contains("[") || rest.contains("]") || rest.contains("\\") {
        throw OriginError.malformedAuthority
    }

    // Split authority from the tail at the first '/', '?' or '#'.
    let tailStart = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? rest.endIndex
    let authority = rest[..<tailStart]
    let tail = rest[tailStart...]

    // --- Authority ---
    guard !authority.isEmpty else { throw OriginError.malformedAuthority }

    let authorityParts = authority.split(separator: ":", omittingEmptySubsequences: false)
    let host: String
    let portText: Substring?
    switch authorityParts.count {
    case 1:
        host = String(authorityParts[0])
        portText = nil
    case 2:
        host = String(authorityParts[0])
        portText = authorityParts[1]
    default:
        // More than one ':' â IPv6 literals and nested colons are refused.
        throw OriginError.malformedAuthority
    }
    guard !host.isEmpty else { throw OriginError.malformedAuthority }

    if let portText {
        // Exactly "443" or absent. Rejects "0443", "abc", "".
        guard portText == "443" else { throw OriginError.nonDefaultPort }
    }

    let originHost: OriginHost
    if allowedDNSHosts.contains(host) {
        originHost = .dns(host)
    } else if isStrictRFC1918IPv4(host) {
        originHost = .ipv4(host)
    } else {
        // Public IPs, loopback, link-local, short/hex/decimal IP forms,
        // leading-zero octets, trailing dots, case variants, suffix and
        // prefix lookalikes â all land here.
        throw OriginError.hostNotAllowed
    }

    // --- Tail: path / query / fragment ---
    if tail.contains("#") { throw OriginError.fragmentNotAllowed }
    if tail.contains("?") { throw OriginError.queryNotAllowed }
    // Origin path must be empty or exactly one slash â nothing else.
    guard tail.isEmpty || tail == "/" else { throw OriginError.pathNotAllowed }

    // --- Stage 2: parse, then require the parser to agree with stage 1. ---
    guard let comps = URLComponents(string: raw) else { throw OriginError.parserDisagreement }
    guard comps.scheme == "https",
          comps.user == nil,
          comps.password == nil,
          comps.host == host,
          comps.port == nil || comps.port == 443,
          comps.query == nil,
          comps.fragment == nil,
          comps.path.isEmpty || comps.path == "/"
    else { throw OriginError.parserDisagreement }

    // --- Stage 3: build the one fixed GET URL from validated parts only. ---
    var out = URLComponents()
    out.scheme = "https"
    out.host = host
    out.port = nil                 // 443 is the default; never emit it explicitly
    out.user = nil
    out.password = nil
    out.path = snapshotPath        // exactly "/v1/room-snapshot"
    out.query = nil
    out.fragment = nil

    guard let url = out.url,
          url.absoluteString == "https://\(host)\(snapshotPath)"
    else { throw OriginError.constructionFailed }

    return RoomSnapshotTarget(host: originHost, url: url)
}

/// Strict RFC1918 IPv4: exactly four decimal octets 0...255, no leading
/// zeros ("010" is octal-ambiguous and refused), no signs, no hex, no
/// short forms, no trailing dot. Only 10/8, 172.16/12, 192.168/16 pass.
private func isStrictRFC1918IPv4(_ host: String) -> Bool {
    let parts = host.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return false }

    var octets: [Int] = []
    for part in parts {
        guard !part.isEmpty,
              part.count <= 3,
              part.allSatisfy({ ("0"..."9").contains($0) }),
              !(part.count > 1 && part.first == "0")
        else { return false }
        guard let value = Int(part), (0...255).contains(value) else { return false }
        octets.append(value)
    }

    switch octets[0] {
    case 10:  return true                            // 10.0.0.0/8
    case 172: return (16...31).contains(octets[1])   // 172.16.0.0/12
    case 192: return octets[1] == 168                // 192.168.0.0/16
    default:  return false
    }
}

// MARK: - Fixed GET request (construction only â never sent here)

/// Builds the fixed GET request for the snapshot endpoint. Performs no
/// network I/O, sets no headers, attaches no credentials. If a caller
/// later sends this request, it must reject every redirect.
func makeSnapshotGETRequest(target: RoomSnapshotTarget) -> URLRequest {
    var request = URLRequest(url: target.url)
    request.httpMethod = "GET"
    return request
}

