//
//  PackDecoder.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import CryptoKit
import Foundation

/// Turns a downloaded city-pack file into a city and its places (Phase 7A).
///
///   lisbon.3f9c….json.gz --gunzip--> JSON bytes --SHA-256--> must equal the manifest's sha256
///                                               --decode-->  {"format": 2, "city": {...}, "places": [...]}
///
/// WHY CHECK THE HASH? The file may come from a CDN, a proxy, a half-finished
/// download. The hash proves the bytes are exactly the ones the server built;
/// anything else is refused before it replaces a single row.
nonisolated enum PackDecoder {
    enum Failure: Error, Equatable {
        case notGzip
        case corrupt
        case hashMismatch(expected: String, actual: String)
        case unsupportedFormat(Int)
    }

    static func decode(_ gzipBytes: Data, expectedSHA256: String) throws -> CityPackDTO {
        let json = try Gunzip.inflate(gzipBytes)
        let actual = sha256Hex(json)
        guard actual.caseInsensitiveCompare(expectedSHA256) == .orderedSame else {
            throw Failure.hashMismatch(expected: expectedSHA256, actual: actual)
        }
        let pack = try JSONDecoder().decode(CityPackDTO.self, from: json)
        guard pack.format == supportedPackFormat else { throw Failure.unsupportedFormat(pack.format) }
        return pack
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// GZIP (RFC 1952) without a library. Foundation can only inflate RAW
/// deflate (`NSData.decompressed(using: .zlib)`), so this reads the gzip
/// wrapper itself:
///
///   10-byte header (1f 8b, method 8, flags, mtime, ...)
///   [optional extra / file name / comment / header CRC, by the flags]
///   the deflate stream
///   8-byte trailer (CRC-32, size)
///
/// Android's GZIPInputStream does all of this in one line.
nonisolated enum Gunzip {
    static func inflate(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count >= 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { throw PackDecoder.Failure.notGzip }
        let flags = bytes[3]
        var offset = 10
        if flags & 0x04 != 0 { // FEXTRA: 2-byte length, then that many bytes
            guard offset + 2 <= bytes.count else { throw PackDecoder.Failure.corrupt }
            offset += 2 + Int(bytes[offset]) + Int(bytes[offset + 1]) << 8
        }
        if flags & 0x08 != 0 { offset = try skipZeroTerminated(bytes, from: offset) } // FNAME
        if flags & 0x10 != 0 { offset = try skipZeroTerminated(bytes, from: offset) } // FCOMMENT
        if flags & 0x02 != 0 { offset += 2 } // FHCRC
        guard offset < bytes.count - 8 else { throw PackDecoder.Failure.corrupt }
        let deflate = Data(bytes[offset..<(bytes.count - 8)])
        do {
            return try (deflate as NSData).decompressed(using: .zlib) as Data
        } catch {
            throw PackDecoder.Failure.corrupt
        }
    }

    private static func skipZeroTerminated(_ bytes: [UInt8], from start: Int) throws -> Int {
        var index = start
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        guard index < bytes.count else { throw PackDecoder.Failure.corrupt }
        return index + 1
    }
}
