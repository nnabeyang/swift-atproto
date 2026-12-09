import Foundation

#if canImport(dnssd)
  import dnssd
#elseif canImport(CResolv)
  import CResolv
#endif

/// Looks up the TXT records of a DNS name.
///
/// Lexicon authority resolution takes one as a parameter so that tests can run
/// without DNS.
protocol TXTRecordLookup: Sendable {
  /// Returns the value of every TXT record of `name`, each record's character
  /// strings joined. Returns an empty array when `name` has no TXT record or
  /// does not exist.
  func txtRecords(named name: String) async throws -> [String]
}

public enum LexiconAuthorityError: Error, CustomStringConvertible, Equatable {
  case lookupFailed(name: String, reason: String)
  case noDID(name: String)
  case multipleDIDs(name: String, dids: [String])
  case invalidDID(name: String, value: String)

  public var description: String {
    switch self {
    case .lookupFailed(let name, let reason):
      "Could not look up the TXT records of \(name): \(reason)"
    case .noDID(let name):
      "\(name) has no TXT record starting with \"did=\", so no DID publishes Lexicons for this authority."
    case .multipleDIDs(let name, let dids):
      "\(name) has more than one TXT record starting with \"did=\" (\(dids.joined(separator: ", "))); it must have exactly one."
    case .invalidDID(let name, let value):
      "The TXT record of \(name) holds \"did=\(value)\", which is not a valid DID."
    }
  }
}

/// The DNS name whose TXT record names the DID that publishes the Lexicons of
/// `authority`, as in
/// https://atproto.com/specs/lexicon#lexicon-publication-and-resolution.
///
/// `authority` is in NSID order (`dev.example.feed`); the name reverses it into
/// a domain (`_lexicon.feed.example.dev`). Domains are case-insensitive, so the
/// name is lowercased.
func lexiconTXTRecordName(authority: String) -> String {
  "_lexicon." + authority.split(separator: ".").reversed().joined(separator: ".").lowercased()
}

/// Picks the DID out of the TXT records of a `_lexicon` name.
///
/// Records that do not start with `did=` are ignored, so the name can carry
/// other TXT records as well. More than one DID is an error rather than a
/// choice, since nothing says which one publishes the Lexicons.
func lexiconDID(fromTXTRecords records: [String], name: String) throws -> String {
  let dids = Array(Set(records.filter { $0.hasPrefix("did=") }.map { String($0.dropFirst(4)) })).sorted()
  guard let did = dids.first else { throw LexiconAuthorityError.noDID(name: name) }
  guard dids.count == 1 else { throw LexiconAuthorityError.multipleDIDs(name: name, dids: dids) }
  guard isValidDID(did) else { throw LexiconAuthorityError.invalidDID(name: name, value: did) }
  return did
}

/// The DID syntax of https://atproto.com/specs/did.
func isValidDID(_ value: String) -> Bool {
  guard value.utf8.count <= 2048 else { return false }
  let parts = value.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
  guard parts.count == 3, parts[0] == "did", !parts[1].isEmpty,
    parts[1].utf8.allSatisfy({ (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) }),
    let last = parts[2].utf8.last, last != UInt8(ascii: ":"), last != UInt8(ascii: "%")
  else { return false }
  return parts[2].utf8.allSatisfy { byte in
    (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
      || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || ".-_:%".utf8.contains(byte)
  }
}

/// Resolves `authority`, in NSID order, to the DID that publishes its Lexicons.
func resolveLexiconAuthority(_ authority: String, lookup: any TXTRecordLookup) async throws -> String {
  let name = lexiconTXTRecordName(authority: authority)
  return try lexiconDID(fromTXTRecords: try await lookup.txtRecords(named: name), name: name)
}

/// Joins the character strings of one TXT record's RDATA, which is a sequence
/// of length-prefixed strings. A value longer than 255 bytes is split across
/// several strings, so they belong together.
func txtRecordValue(rdata: some Collection<UInt8>) throws -> String {
  var bytes = [UInt8]()
  var index = rdata.startIndex
  while index != rdata.endIndex {
    let length = Int(rdata[index])
    index = rdata.index(after: index)
    guard rdata.distance(from: index, to: rdata.endIndex) >= length else {
      throw DNSMessageError.truncated
    }
    let end = rdata.index(index, offsetBy: length)
    bytes.append(contentsOf: rdata[index..<end])
    index = end
  }
  return String(decoding: bytes, as: UTF8.self)
}

enum DNSMessageError: Error, Equatable {
  case truncated
}

/// Reads the TXT records in the answer section of a DNS response
/// (RFC 1035, section 4.1).
///
/// Other answer records, such as the CNAMEs a resolver followed on the way, are
/// skipped.
func parseTXTRecords(inDNSResponse message: [UInt8]) throws -> [String] {
  var reader = DNSMessageReader(message: message)
  let header = try reader.read(count: 12)
  let questionCount = Int(header[4]) << 8 | Int(header[5])
  let answerCount = Int(header[6]) << 8 | Int(header[7])
  for _ in 0..<questionCount {
    try reader.skipName()
    _ = try reader.read(count: 4)  // QTYPE, QCLASS
  }
  var records = [String]()
  for _ in 0..<answerCount {
    try reader.skipName()
    let fields = try reader.read(count: 10)  // TYPE, CLASS, TTL, RDLENGTH
    let type = Int(fields[0]) << 8 | Int(fields[1])
    let rdataLength = Int(fields[8]) << 8 | Int(fields[9])
    let rdata = try reader.read(count: rdataLength)
    if type == 16 {  // TXT
      records.append(try txtRecordValue(rdata: rdata))
    }
  }
  return records
}

private struct DNSMessageReader {
  let message: [UInt8]
  var offset = 0

  // Returns an Array rather than a slice so that callers index from zero.
  mutating func read(count: Int) throws -> [UInt8] {
    guard message.count - offset >= count else { throw DNSMessageError.truncated }
    defer { offset += count }
    return Array(message[offset..<offset + count])
  }

  // A name is a sequence of labels ending in an empty one, or in a two-byte
  // pointer to a name elsewhere in the message. Only its length matters here.
  mutating func skipName() throws {
    while true {
      let length = try read(count: 1).first!
      if length == 0 { return }
      if length & 0xC0 == 0xC0 {
        _ = try read(count: 1)
        return
      }
      _ = try read(count: Int(length))
    }
  }
}

/// Looks up TXT records with the operating system's resolver.
///
/// macOS uses `dnssd`, which asks mDNSResponder over IPC. The sandbox that
/// SwiftPM runs command plugins in allows network connections to port 443
/// only, so `res_query`, which sends its own queries to port 53, fails there.
/// SwiftPM does not sandbox plugins on Linux, where `res_query` is used.
struct SystemTXTRecordLookup: TXTRecordLookup {
  /// How long to wait for an answer before giving up.
  var timeout: Duration = .seconds(10)

  func txtRecords(named name: String) async throws -> [String] {
    // Both APIs block, so they run off the cooperative thread pool.
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global().async {
        continuation.resume(with: Result { try lookUp(name) })
      }
    }
  }

  #if canImport(dnssd)
    private final class QueryState {
      var records = [String]()
      var error: DNSServiceErrorType = DNSServiceErrorType(kDNSServiceErr_NoError)
      var finished = false
    }

    private func lookUp(_ name: String) throws -> [String] {
      let state = QueryState()
      var serviceRef: DNSServiceRef?
      // `kDNSServiceFlagsReturnIntermediates` makes a missing record arrive as
      // an error instead of no callback at all, so the query can end without
      // waiting for the timeout.
      let flags = DNSServiceFlags(kDNSServiceFlagsTimeout | kDNSServiceFlagsReturnIntermediates)
      let setupError = DNSServiceQueryRecord(
        &serviceRef, flags, 0, name, UInt16(kDNSServiceType_TXT), UInt16(kDNSServiceClass_IN),
        { _, flags, _, error, _, _, _, length, rdata, _, context in
          let state = Unmanaged<QueryState>.fromOpaque(context!).takeUnretainedValue()
          if error != kDNSServiceErr_NoError {
            state.error = error
            state.finished = true
            return
          }
          if flags & DNSServiceFlags(kDNSServiceFlagsAdd) != 0, let rdata {
            let bytes = UnsafeRawBufferPointer(start: rdata, count: Int(length))
            if let value = try? txtRecordValue(rdata: bytes) {
              state.records.append(value)
            }
          }
          if flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0 {
            state.finished = true
          }
        },
        Unmanaged.passUnretained(state).toOpaque())
      guard setupError == kDNSServiceErr_NoError, let serviceRef else {
        throw LexiconAuthorityError.lookupFailed(name: name, reason: "dnssd error \(setupError)")
      }
      defer { DNSServiceRefDeallocate(serviceRef) }

      var descriptor = pollfd(fd: DNSServiceRefSockFD(serviceRef), events: Int16(POLLIN), revents: 0)
      let deadline = ContinuousClock.now + timeout
      while !state.finished {
        let remaining = deadline - ContinuousClock.now
        guard remaining > .zero else {
          throw LexiconAuthorityError.lookupFailed(name: name, reason: "timed out")
        }
        let milliseconds = Int32(remaining.components.seconds * 1000 + remaining.components.attoseconds / 1_000_000_000_000_000)
        if poll(&descriptor, 1, max(milliseconds, 1)) > 0 {
          let error = DNSServiceProcessResult(serviceRef)
          guard error == kDNSServiceErr_NoError else {
            throw LexiconAuthorityError.lookupFailed(name: name, reason: "dnssd error \(error)")
          }
        }
      }
      switch Int(state.error) {
      case kDNSServiceErr_NoError:
        return state.records
      case kDNSServiceErr_NoSuchRecord, kDNSServiceErr_NoSuchName:
        return []
      case kDNSServiceErr_Timeout:
        throw LexiconAuthorityError.lookupFailed(name: name, reason: "timed out")
      default:
        throw LexiconAuthorityError.lookupFailed(name: name, reason: "dnssd error \(state.error)")
      }
    }
  #elseif canImport(CResolv)
    private func lookUp(_ name: String) throws -> [String] {
      var answer = [UInt8](repeating: 0, count: 65535)
      var herror: Int32 = 0
      let length = swift_atproto_res_query_txt(name, &answer, Int32(answer.count), &herror)
      guard length >= 0 else {
        switch herror {
        case 1, 4:  // HOST_NOT_FOUND, NO_DATA
          return []
        case 2:  // TRY_AGAIN
          throw LexiconAuthorityError.lookupFailed(name: name, reason: "no response from the DNS server")
        default:
          throw LexiconAuthorityError.lookupFailed(name: name, reason: "resolver error \(herror)")
        }
      }
      return try parseTXTRecords(inDNSResponse: Array(answer.prefix(Int(length))))
    }
  #else
    private func lookUp(_ name: String) throws -> [String] {
      throw LexiconAuthorityError.lookupFailed(name: name, reason: "DNS lookups are not supported on this platform")
    }
  #endif
}
