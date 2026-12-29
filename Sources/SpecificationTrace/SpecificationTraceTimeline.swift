// Adapted from SpecificationCore. See NOTICE for the original MIT license.
import Foundation
#if canImport(Dispatch)
import Dispatch
#endif

/// A display position, meaningful only within a single timeline.
public struct SpecificationTracePosition: Hashable, Sendable {
    public let sequence: UInt64
    public let elapsedNanoseconds: UInt64
    fileprivate let origin: TraceToken?

    /// Reconstitutes display data. Only a timeline can mint an insertable mark.
    public init(sequence: UInt64, elapsedNanoseconds: UInt64) {
        self.sequence = sequence
        self.elapsedNanoseconds = elapsedNanoseconds
        origin = nil
    }

    fileprivate init(sequence: UInt64, elapsedNanoseconds: UInt64, origin: TraceToken) {
        self.sequence = sequence
        self.elapsedNanoseconds = elapsedNanoseconds
        self.origin = origin
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sequence == rhs.sequence && lhs.elapsedNanoseconds == rhs.elapsedNanoseconds
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(sequence)
        hasher.combine(elapsedNanoseconds)
    }
}

/// The lock serializes both sequence allocation and sampling of the elapsed time.
public final class SpecificationTraceTimeline: @unchecked Sendable {
    private let lock = NSLock()
    private let token = TraceToken()
    private let origin = uptimeNanoseconds
    private var nextSequence: UInt64 = 0

    public init() {}

    func issued(_ mark: SpecificationTracePosition) -> Bool {
        mark.origin === token
    }

    #if !canImport(Dispatch)
    private static let epoch = ContinuousClock.now
    #endif

    /// A monotonic reading for computing local durations, including on WASI.
    public static var uptimeNanoseconds: UInt64 {
        #if canImport(Dispatch)
        DispatchTime.now().uptimeNanoseconds
        #else
        let origin = epoch
        let elapsed = origin.duration(to: .now).components
        return UInt64(elapsed.seconds) * 1_000_000_000 + UInt64(elapsed.attoseconds / 1_000_000_000)
        #endif
    }

    public func mark() -> SpecificationTracePosition {
        lock.lock()
        defer { lock.unlock() }
        nextSequence += 1
        return SpecificationTracePosition(
            sequence: nextSequence,
            elapsedNanoseconds: Self.uptimeNanoseconds - origin,
            origin: token
        )
    }
}
