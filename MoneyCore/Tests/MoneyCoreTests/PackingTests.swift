import Foundation
import Testing
@testable import MoneyCore

@Suite struct PackingTests {
    let text = Data(String(repeating: "Lunch 🍛, dinner. ", count: 500).utf8)

    @Test func checksumMatchesTheStandardOne() {
        #expect(Packing.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(Packing.checksum(Data()) == 0)
    }

    @Test func gzipIsSmallerAndComesBackTheSame() throws {
        let packed = try Packing.gzip(text)
        #expect(packed.count < text.count / 10)
        #expect(Packing.isGzip(packed))
        #expect(!Packing.isGzip(text))
        #expect(try Packing.gunzip(packed) == text)
        #expect(try Packing.gunzip(Packing.gzip(Data())) == Data())
        // A slice doesn't start at index 0.
        #expect(try Packing.gunzip((Data([1, 2, 3]) + packed).dropFirst(3)) == text)
    }

    @Test func aDamagedOrCutFileIsNoticed() throws {
        let packed = try Packing.gzip(text)
        for place in [packed.count / 2, packed.count - 6, packed.count - 2] {
            var damaged = packed
            damaged[place] ^= 0x10
            #expect(throws: PackingError.self) { try Packing.gunzip(damaged) }
        }
        for length in [2, 9, 17, packed.count / 2, packed.count - 1] {
            #expect(throws: PackingError.self) { try Packing.gunzip(packed.prefix(length)) }
        }
    }

    @Test func filesComeBackOutOfAZip() throws {
        let zip = try Packing.zip([("one.txt", text), ("folder/two 🍛.txt", Data("two".utf8)), ("empty.txt", Data())])
        let files = try Packing.unzip(zip)
        #expect(files == ["one.txt": text, "folder/two 🍛.txt": Data("two".utf8), "empty.txt": Data()])
        #expect(try Packing.unzip((Data([1, 2, 3]) + zip).dropFirst(3)) == files)
    }

    @Test func aZipCanBeWrittenAndReadPieceByPiece() throws {
        var file = Data(), pieces = 0
        var writer = Packing.ZipWriter { file += $0; pieces += 1 }
        try writer.add("one.txt", text)
        try writer.add("two.jpg", text, isPacked: false)
        try writer.finish()
        #expect(pieces > 2 && file.count > text.count && file.count < text.count * 2)
        let archive = try Packing.Archive(file)
        #expect(archive.names == ["one.txt", "two.jpg"])
        #expect(try archive.content("two.jpg") == text && archive.content("one.txt") == text)
        #expect(throws: PackingError.self) { try archive.content("three.txt") }
        #expect(Packing.isZip(file) && !Packing.isZip(text) && !Packing.isZip(Data()))
        // Only the damaged one is lost.
        file[file.range(of: text)!.lowerBound + 5] ^= 0x10
        let damaged = try Packing.Archive(file)
        #expect(throws: PackingError.self) { try damaged.content("two.jpg") }
        #expect(try damaged.content("one.txt") == text)
    }

    @Test func aDamagedOrCutZipIsNoticed() throws {
        let zip = try Packing.zip([("one.txt", text)])
        var damaged = zip
        damaged[60] ^= 0x10
        #expect(throws: PackingError.self) { try Packing.unzip(damaged) }
        for length in [0, 3, 40, zip.count / 2, zip.count - 1] {
            #expect(throws: PackingError.self) { try Packing.unzip(zip.prefix(length)) }
        }
        #expect(throws: PackingError.self) { try Packing.unzip(text) }
    }

    #if os(macOS)
    func run(_ tool: String, _ arguments: [String]) throws -> (status: Int32, output: Data) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }

    @Test func otherProgramsCanOpenBoth() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let gzip = folder.appending(path: "a.gz"), zip = folder.appending(path: "a.zip")
        try Packing.gzip(text).write(to: gzip)
        #expect(try run("/usr/bin/gunzip", ["-c", gzip.path]).output == text)

        var content = Data()
        var writer = Packing.ZipWriter { content += $0 }
        for (name, isPacked) in [("one.txt", true), ("folder/two.txt", false), ("empty.txt", true)] {
            try writer.add(name, name == "one.txt" ? text : name == "empty.txt" ? Data() : Data("two".utf8), isPacked: isPacked)
        }
        try writer.finish()
        try content.write(to: zip)
        #expect(try run("/usr/bin/unzip", ["-t", zip.path]).status == 0)
        #expect(try run("/usr/bin/unzip", ["-p", zip.path, "one.txt"]).output == text)
        #expect(try run("/usr/bin/unzip", ["-p", zip.path, "folder/two.txt"]).output == Data("two".utf8))
    }

    @Test func zipsFromOtherProgramsOpen() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let big = folder.appending(path: "big.txt"), small = folder.appending(path: "small.txt")
        try text.write(to: big)
        try Data("s".utf8).write(to: small)
        // One is packed and one is stored as it is.
        for level in ["-9", "-0"] {
            let zip = folder.appending(path: "a\(level).zip")
            #expect(try run("/usr/bin/zip", ["-q", "-j", level, zip.path, big.path, small.path]).status == 0)
            #expect(try Packing.unzip(Data(contentsOf: zip)) == ["big.txt": text, "small.txt": Data("s".utf8)])
        }
    }
    #endif
}
