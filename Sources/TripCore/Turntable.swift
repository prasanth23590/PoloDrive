/// Pictures of something taken from all around, one after the other.
public struct Turntable: Sendable {
    public let frames: Int
    public init(frames: Int) { self.frames = frames }

    /// The picture for an angle. Any angle will do: it goes round and round, in both directions.
    public func frame(at degrees: Double) -> Int {
        let i = Int((degrees / 360 * Double(frames)).rounded()) % frames
        return i < 0 ? i + frames : i
    }
}
