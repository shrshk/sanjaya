/// Keeps the delay short on a slow network. When too much waits to be sent, frames are left out until the network has
/// caught up, and the picture starts again from a keyframe.
public struct VideoPacer: Sendable {
    /// About a third of a second at the usual bitrate.
    static let most = 800_000
    static let caughtUp = 60_000

    public enum Choice: Equatable, Sendable { case send, skip, skipAndAskForKeyframe }

    private var skipping = false
    private var asked = false

    public init() {}

    /// `backlog` is the number of bytes that wait.
    public mutating func choose(isKeyframe: Bool, backlog: Int) -> Choice {
        if !skipping {
            if backlog <= Self.most { return .send }
            skipping = true
            asked = false
        }
        guard backlog <= Self.caughtUp else { return .skip }
        if isKeyframe {
            skipping = false
            return .send
        }
        defer { asked = true }
        return asked ? .skip : .skipAndAskForKeyframe
    }
}
