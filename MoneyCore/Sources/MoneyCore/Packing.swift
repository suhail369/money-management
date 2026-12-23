import Foundation

package enum PackingError: LocalizedError {
    case damaged, tooLarge

    package var errorDescription: String? { self == .damaged ? "This file is damaged." : "This file would be too large." }
}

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

    package static func isZip(_ data: Data) -> Bool { data.starts(with: [0x50, 0x4B, 3, 4]) }

    package static func zip(_ files: [(name: String, content: Data)]) throws -> Data {
        var archive = Data()
        var writer = ZipWriter { archive += $0 }
        for file in files { try writer.add(file.name, file.content) }
        try writer.finish()
        return archive
    }

    /// Everything inside a zip by name, also one made by another program.
    package static func unzip(_ file: Data) throws -> [String: Data] {
        let archive = try Archive(file)
        return try Dictionary(uniqueKeysWithValues: archive.names.map { ($0, try archive.content($0)) })
    }

    /// Makes a zip piece by piece, so a large one never has to fit in memory.
    package struct ZipWriter {
        private let write: (Data) throws -> Void
        private var directory = Data(), size = 0, count = 0

        package init(_ write: @escaping (Data) throws -> Void) { self.write = write }

        /// Pictures are as small as they get, so packing them would only take time.
        package mutating func add(_ name: String, _ content: Data, isPacked: Bool = true) throws {
            let start = size, name = Data(name.utf8), packed = isPacked ? try deflate(content) : content
            // What the format can hold.
            guard start + packed.count + name.count < Int(UInt32.max) - 1_000_000, count < Int(UInt16.max) else { throw PackingError.tooLarge }
            var details = Data()
            details.append(number: UInt16(20))
            // Names are UTF-8.
            details.append(number: UInt16(0x0800))
            details.append(number: UInt16(isPacked ? 8 : 0))
            // Midnight on 1 January 1980, the earliest a zip can hold.
            details.append(number: UInt16(0))
            details.append(number: UInt16(0x0021))
            details.append(number: checksum(content))
            details.append(number: UInt32(packed.count))
            details.append(number: UInt32(content.count))
            details.append(number: UInt16(name.count))
            details.append(number: UInt16(0))

            directory.append(number: UInt32(0x0201_4B50))
            directory.append(number: UInt16(20))
            directory += details
            directory += Data(count: 10)
            directory.append(number: UInt32(start))
            directory += name

            var header = Data()
            header.append(number: UInt32(0x0403_4B50))
            try put(header + details + name)
            try put(packed)
            count += 1
        }

        package mutating func finish() throws {
            let start = size
            var end = directory
            end.append(number: UInt32(0x0605_4B50))
            end += Data(count: 4)
            end.append(number: UInt16(count))
            end.append(number: UInt16(count))
            end.append(number: UInt32(directory.count))
            end.append(number: UInt32(start))
            end += Data(count: 2)
            try put(end)
        }

        private mutating func put(_ data: Data) throws {
            try write(data)
            size += data.count
        }
    }

    /// A zip that is open for reading. Each file is only unpacked and checked when it is asked for.
    package struct Archive: Sendable {
        private struct Item { let method, sum, packedSize, size, start: Int }

        private let archive: Data
        private var items: [String: Item] = [:]

        package var names: [String] { items.keys.sorted() }

        package init(_ file: Data) throws {
            // Starts at index 0, also for a part of something longer. Makes no copy otherwise.
            archive = file.startIndex == 0 ? file : Data(file)
            let endSize = 22, longestComment = 65_535, archive = archive
            let end = stride(from: archive.count - endSize, through: max(0, archive.count - endSize - longestComment), by: -1)
                .first { (try? archive.number(4, at: $0)) == 0x0605_4B50 }
            guard let end else { throw PackingError.damaged }

            var place = try archive.number(4, at: end + 16)
            for _ in 0..<(try archive.number(2, at: end + 10)) {
                guard try archive.number(4, at: place) == 0x0201_4B50 else { throw PackingError.damaged }
                let nameSize = try archive.number(2, at: place + 28), name = String(decoding: try archive.part(nameSize, at: place + 46), as: UTF8.self)
                items[name] = Item(method: try archive.number(2, at: place + 10), sum: try archive.number(4, at: place + 16),
                                   packedSize: try archive.number(4, at: place + 20), size: try archive.number(4, at: place + 24),
                                   start: try archive.number(4, at: place + 42))
                place += 46 + nameSize + (try archive.number(2, at: place + 30)) + (try archive.number(2, at: place + 32))
            }
        }

        package func content(_ name: String) throws -> Data {
            guard let item = items[name], try archive.number(4, at: item.start) == 0x0403_4B50, item.size <= largest else { throw PackingError.damaged }
            let names = try archive.number(2, at: item.start + 26) + archive.number(2, at: item.start + 28)
            let packed = try archive.part(item.packedSize, at: item.start + 30 + names)
            let content: Data? = switch item.method {
            case 0: packed
            case 8: item.size == 0 ? Data() : try? inflate(packed)
            default: nil
            }
            guard let content, content.count == item.size, checksum(content) == UInt32(item.sum) else { throw PackingError.damaged }
            return content
        }
    }

    /// Far more than years of entries. Anything bigger isn't one of these files.
    private static let largest = 200_000_000
}

private extension Data {
    /// Smallest byte first, as both formats store numbers.
    mutating func append(number: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) }
    }

    func part(_ size: Int, at place: Int) throws -> Data {
        guard place >= 0, size >= 0, place + size <= count else { throw PackingError.damaged }
        return Data(self[place..<place + size])
    }

    func number(_ size: Int, at place: Int) throws -> Int { try part(size, at: place).reversed().reduce(0) { $0 << 8 | Int($1) } }
}
