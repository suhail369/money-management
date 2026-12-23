import Foundation
import Testing
@testable import MoneyStorage

/// Random lives of the app, each checked after every step. For a longer run:
/// `SIMULATED_LIVES=2000 SIMULATED_STEPS=300 swift test --filter SimulationTests`
@MainActor @Suite struct SimulationTests {
    nonisolated static func setting(_ name: String, or usual: Int) -> Int { ProcessInfo.processInfo.environment[name].flatMap(Int.init) ?? usual }
    nonisolated static let first = UInt64(setting("SIMULATED_FROM", or: 1)), lives = first..<first + UInt64(setting("SIMULATED_LIVES", or: 12)), steps = setting("SIMULATED_STEPS", or: 150)

    @Test(arguments: lives) func noRuleIsBroken(seed: UInt64) throws {
        let world = try World(seed: seed)
        world.live(Self.steps)
        #expect(world.broken == [])
    }

    /// Otherwise a broken rule couldn't be looked at again.
    @Test(arguments: [1, 2] as [UInt64]) func theSameSeedLivesTheSameLife(seed: UInt64) throws {
        let first = try World(seed: seed), second = try World(seed: seed)
        first.live(Self.steps)
        second.live(Self.steps)
        #expect(first.log == second.log)
        #expect(first.contents == second.contents)
    }
}
