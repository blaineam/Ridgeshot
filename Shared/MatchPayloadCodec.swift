import Foundation
import Compression
import RidgeshotCore

/// Encode / decode a `Match` for transport inside an MSMessage URL.
///
/// **Why this exists.** MSMessage's `url` property is the only payload
/// channel we have for moving Match state between iMessage participants.
/// Apple doesn't publish a hard URL-length cap, but in practice anything
/// past ~16 KB starts getting silently dropped by `MSConversation.insert`
/// — and a serialised Classic match (6 ends × 5 shots × 2 players = 60
/// `Shot` records, each carrying station/wind/scene/aim/hit metadata)
/// trips that cap pretty quickly. We pay a few extra bytes for an LZFSE
/// pass and the encoded payload drops by ~70%, which is enough to fit
/// every supported format (Quickfire / Classic / Tournament, Olympic or
/// 3D Animals) with comfortable headroom.
///
/// **Wire format.**
///   * Compressed payloads are prefixed with `z.` so the decoder can
///     distinguish them from older raw-JSON bubbles. Everything after
///     the prefix is base64.
///   * Legacy raw-JSON-base64 payloads (no prefix) still decode — we
///     fall through to a plain JSONDecoder pass when the marker is
///     missing or decompression fails. This means an existing
///     in-progress conversation from before this codec landed won't
///     break when one side updates first.
///
/// **Compression choice.** LZFSE is Apple-tuned, available everywhere
/// since iOS 9, decodes faster than zlib, and gets within ~5% of zlib's
/// ratio on JSON. Frame-format is implicit so we don't need a separate
/// length header.
public enum MatchPayloadCodec {

    /// Magic prefix written ahead of the base64 of a compressed payload.
    /// Stays out of base64's character set (`A-Z0-9+/=`) so it can't be
    /// confused with the start of a legacy raw-JSON payload.
    private static let compressedPrefix = "z."

    /// Longest encoded payload accepted (the largest real match is ~16 KB).
    static let maxEncodedBytes = 128 * 1024
    /// Largest decompressed JSON accepted.
    static let maxJSONBytes = 512 * 1024

    /// Encode a Match into the string we drop into the URL query.
    /// Compresses when compression actually helps; otherwise falls back
    /// to raw-JSON base64 so we never make the payload larger than the
    /// uncompressed form would have been.
    public static func encode(_ match: Match) -> String {
        guard let json = try? JSONEncoder().encode(match) else { return "" }
        if let compressed = compress(json), compressed.count < json.count {
            return compressedPrefix + compressed.base64EncodedString()
        }
        // Fallback — either compression failed or it made the payload
        // bigger (tiny matches sometimes do). Write the raw form so an
        // older receiver still decodes us.
        return json.base64EncodedString()
    }

    /// Decode a string previously produced by `encode(_:)` — or by any
    /// older client that still ships raw-JSON base64 — back into a
    /// `Match`. Returns nil on any failure so callers can fall through
    /// to their existing "no payload" branch.
    public static func decode(_ string: String) -> Match? {
        // The payload arrives from a ridgeshot:// link (any app or web page can
        // fire one) or a peer's bubble. Cap the input before base64 / LZFSE work.
        guard string.utf8.count <= maxEncodedBytes else { return nil }
        if string.hasPrefix(compressedPrefix) {
            let base64 = String(string.dropFirst(compressedPrefix.count))
            guard let compressed = Data(base64Encoded: base64),
                  let json = decompress(compressed),
                  let match = try? JSONDecoder().decode(Match.self, from: json)
            else { return nil }
            return match
        }
        // Legacy raw JSON base64.
        guard let data = Data(base64Encoded: string), data.count <= maxJSONBytes,
              let match = try? JSONDecoder().decode(Match.self, from: data)
        else { return nil }
        return match
    }

    // MARK: - Compression primitives

    /// LZFSE-encode a buffer. Returns nil on failure (rare — typically
    /// only when the destination buffer can't hold the worst-case
    /// expansion, which we size generously).
    private static func compress(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        // Worst-case expansion for LZFSE is ~input.count + a small
        // header. We give it room and let the algorithm tell us how
        // much was actually used.
        let capacity = input.count + 1024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { destination.deallocate() }
        let written = input.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            guard let base = src.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return compression_encode_buffer(destination, capacity,
                                             base, input.count,
                                             nil, COMPRESSION_LZFSE)
        }
        guard written > 0 else { return nil }
        return Data(bytes: destination, count: written)
    }

    /// LZFSE-decode a buffer. Allocates a generous output capacity (8×
    /// input or 64 KB, whichever is larger) so even the worst-case
    /// expansion of a Classic match fits in one shot. Returns nil on
    /// truncation / corruption.
    private static func decompress(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        let capacity = min(max(input.count * 8, 64 * 1024), maxJSONBytes)
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { destination.deallocate() }
        let written = input.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            guard let base = src.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            return compression_decode_buffer(destination, capacity,
                                             base, input.count,
                                             nil, COMPRESSION_LZFSE)
        }
        guard written > 0 else { return nil }
        return Data(bytes: destination, count: written)
    }
}
