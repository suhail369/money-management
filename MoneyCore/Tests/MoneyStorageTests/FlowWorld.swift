import MoneyCore

/// Drives a state machine without any file, database or clock: random taps, with the answers of the outside world coming late,
/// in any order and as often failing as not. The seed decides everything.
struct FlowWorld<Flow: StateMachine> {
    private(set) var flow: Flow
    /// What was asked of the outside world and isn't answered yet.
    private(set) var waiting: [Flow.Effect] = []
    private var random: Seeded

    init(_ flow: Flow, seed: UInt64) { (self.flow, random) = (flow, Seeded(seed)) }

    mutating func chance(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }

    mutating func send(_ event: Flow.Event) { if let effect = flow.take(event) { waiting.append(effect) } }

    /// One tap, or one answer. `check` looks at every step.
    mutating func live(_ steps: Int, taps: @autoclosure () -> [Flow.Event], answers: (Flow.Effect) -> [Flow.Event], check: (_ before: Flow, _ event: Flow.Event, _ after: FlowWorld) -> Void) {
        for _ in 0..<steps {
            let before = flow, event: Flow.Event
            if !waiting.isEmpty, chance(1...2) == 1 {
                event = answers(waiting.remove(at: chance(0...waiting.count - 1))).randomElement(using: &random)!
            } else {
                event = taps().randomElement(using: &random)!
            }
            send(event)
            check(before, event, self)
        }
    }
}

/// Holds something back until the test lets it go on, like a file that iCloud still has to download.
@MainActor final class Gate {
    private var isOpen = false, waiting: [CheckedContinuation<Void, Never>] = []

    func pass() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }

    func open() {
        isOpen = true
        for one in waiting { one.resume() }
        waiting = []
    }
}

/// Lets everything that can run do so.
@MainActor func settle() async { for _ in 0..<20 { await Task.yield() } }
