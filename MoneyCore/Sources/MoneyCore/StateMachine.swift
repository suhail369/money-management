/// Something with a few clear states, such as an import. One function says what each event does, and it touches nothing outside:
/// files, the database and Face ID are asked for with an effect, and their answer comes back as another event.
///
/// An event that doesn't fit the state is ignored. That covers taps that come twice and answers that come too late.
public protocol StateMachine {
    associatedtype Event
    associatedtype Effect

    /// Returns what has to be done outside now.
    mutating func take(_ event: Event) -> Effect?
}
