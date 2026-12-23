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

        try Packing.zip([("one.txt", text), ("folder/two.txt", Data("two".utf8)), ("empty.txt", Data())]).write(to: zip)
        #expect(try run("/usr/bin/unzip", ["-t", zip.path]).status == 0)
        #expect(try run("/usr/bin/unzip", ["-p", zip.path, "one.txt"]).output == text)
        #expect(try run("/usr/bin/unzip", ["-p", zip.path, "folder/two.txt"]).output == Data("two".utf8))
    }
    #endif
}
