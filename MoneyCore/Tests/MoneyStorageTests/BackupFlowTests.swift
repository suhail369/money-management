import Foundation
import MoneyCore
import Testing
@testable import MoneyStorage

/// The daily backup without a folder or a clock.
@Suite struct BackupFlowTests {
    let today = Day(2026, 12, 23), safe = Data("safe".utf8), other = Data("other".utf8)

    func need(_ changes: Int, isEmpty: Bool = false) -> BackupFlow.Need { BackupFlow.Need(changes: changes, day: today, isEmpty: isEmpty) }

    func saved(_ name: String = "Today") -> BackupFlow.Saved { BackupFlow.Saved(fileName: name, folderName: "Safe", newBookmark: nil, photoProblem: nil) }

    @Test func aSaveThatFailedIsTriedAgainOnlyWhenAsked() throws {
        var flow = BackupFlow()
        #expect(flow.take(.folderChosen(safe, name: "Safe", need(1))) == .save(BackupFlow.Job(bookmark: safe, day: today, changes: 1, replacing: nil)))
        #expect(flow.isRunning)
        #expect(flow.take(.notSaved("Full", need(1))) == nil)
        #expect(!flow.isRunning && flow.problem == "Full" && flow.lastDate == nil)
        #expect(flow.take(.asked(need(1))) != nil)
        #expect(flow.take(.saved(saved(), madeAt: today.date(), need(1))) == nil)
        #expect(flow.problem == nil && flow.lastDate == today.date())
        #expect(flow.take(.asked(need(1))) == nil)
    }

    /// Whatever is tapped, and however late the answers come.
    @Test(arguments: 1...300 as ClosedRange<UInt64>) func onlyOneAtATimeAndNothingIsForgotten(seed: UInt64) throws {
        var world = FlowWorld(BackupFlow(), seed: seed), changes = 1, asked: Int?, bookmark: Data?
        world.live(60, taps: {
            // The user keeps using the app.
            changes += seed % 3 == 0 ? 0 : 1
            return [.asked(need(changes)), .asked(need(changes)), .folderChosen(safe, name: "Safe", need(changes)), .folderChosen(other, name: "Other", need(changes)), .turnedOff,
                    .folderRefused("No"), .restored(changes: changes)]
        }()) { effect in
            guard case .save(let job) = effect else { return [] }
            return [.saved(saved("\(job.changes)"), madeAt: Date(timeIntervalSince1970: Double(job.changes)), need(changes)), .notSaved("Full", need(changes))]
        } check: { before, event, world in
            #expect(world.waiting.count <= 1)
            switch event {
            case .asked(let need): asked = need.changes
            case .folderChosen(let new, _, let need): (bookmark, asked) = (new, need.changes)
            case .turnedOff, .folderRefused: (bookmark, asked) = (nil, nil)
            default: break
            }
            #expect(world.flow.folder?.bookmark == bookmark)
            if world.waiting.isEmpty { #expect(!world.flow.isRunning) }
            // Once nothing runs any more, the last thing asked for is saved, or it says what went wrong.
            if bookmark != nil, let asked, world.waiting.isEmpty { #expect(world.flow.problem != nil || world.flow.savedChanges >= asked) }
        }
    }
}
