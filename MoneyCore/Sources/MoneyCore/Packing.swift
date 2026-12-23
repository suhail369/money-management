import Foundation

package enum PackingError: Error { case damaged }

/// Makes files smaller, in formats every computer can open.
package enum Packing {
    /// CRC-32, as gzip and zip expect it.
    package static func checksum(_ data: Data) -> UInt32 {
        ~data.reduce(~0) { crc, byte in table[Int(UInt8(truncatingIfNeeded: crc) ^ byte)] ^ (crc >> 8) }
    }

    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    // MARK: One file

    private static let gzipHeader = Data([0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 0xFF])

    package static func isGzip(_ data: Data) -> Bool { data.starts(with: gzipHeader.prefix(2)) }

    package static func gzip(_ data: Data) throws -> Data {
        var file = gzipHeader
        file += try deflate(data) + ending(data)
        return file
    }

    /// Lets the reader notice damage.
    private static func ending(_ data: Data) -> Data {
        var ending = Data()
        ending.append(number: checksum(data))
        ending.append(number: UInt32(truncatingIfNeeded: data.count))
        return ending
    }

    package static func gunzip(_ file: Data) throws -> Data {
        let file = Data(file)
        // The third byte is the method and the fourth says there are extras, which these files never have.
        guard isGzip(file), file.count >= gzipHeader.count + 10, file[2] == 8, file[3] == 0 else { throw PackingError.damaged }
        guard let data = try? inflate(file.dropFirst(gzipHeader.count).dropLast(8)), file.suffix(8) == ending(data) else { throw PackingError.damaged }
        return data
    }

    private static let emptyDeflated = Data([3, 0])

    private static func deflate(_ data: Data) throws -> Data {
        data.isEmpty ? emptyDeflated : try (data as NSData).compressed(using: .zlib) as Data
    }

    private static func inflate(_ data: Data) throws -> Data {
        data == emptyDeflated ? Data() : try (Data(data) as NSData).decompressed(using: .zlib) as Data
    }

    // MARK: Several files

    package static func zip(_ files: [(name: String, content: Data)]) throws -> Data {
        var archive = Data(), directory = Data()
        for file in files {
            let name = Data(file.name.utf8), packed = try deflate(file.content)
            var details = Data()
            details.append(number: UInt16(20))
            // Names are UTF-8.
            details.append(number: UInt16(0x0800))
            details.append(number: UInt16(8))
            // Midnight on 1 January 1980, the earliest a zip can hold.
            details.append(number: UInt16(0))
            details.append(number: UInt16(0x0021))
            details.append(number: checksum(file.content))
            details.append(number: UInt32(packed.count))
            details.append(number: UInt32(file.content.count))
            details.append(number: UInt16(name.count))
            details.append(number: UInt16(0))

            directory.append(number: UInt32(0x0201_4B50))
            directory.append(number: UInt16(20))
            directory += details
            directory += Data(count: 10)
            directory.append(number: UInt32(archive.count))
            directory += name

            archive.append(number: UInt32(0x0403_4B50))
            archive += details + name + packed
        }
        let start = archive.count
        archive += directory
        archive.append(number: UInt32(0x0605_4B50))
        archive += Data(count: 4)
        archive.append(number: UInt16(files.count))
        archive.append(number: UInt16(files.count))
        archive.append(number: UInt32(directory.count))
        archive.append(number: UInt32(start))
        archive += Data(count: 2)
        return archive
    }
}

private extension Data {
    /// Smallest byte first, as both formats store numbers.
    mutating func append(number: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) }
    }
}
