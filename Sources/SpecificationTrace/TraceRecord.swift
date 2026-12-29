/// Retain the token itself so an allocator cannot recycle an outstanding identity.
final class TraceToken: Sendable, Hashable {
    static func == (lhs: TraceToken, rhs: TraceToken) -> Bool { lhs === rhs }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}

/// An in-memory occurrence. The stage type stays opaque in shared diagnostics.
public struct TraceIdentity: Hashable, Sendable {
    let invocation: TraceToken
    private let occurrence = TraceToken()
    private let stage: ObjectIdentifier

    init<Stage>(_ stage: Stage.Type, invocation: TraceToken) {
        self.invocation = invocation
        self.stage = ObjectIdentifier(stage)
    }

    /// Compare stage identity without exposing a type name.
    public func `is`<Stage>(_ type: Stage.Type) -> Bool {
        stage == ObjectIdentifier(type)
    }
}

/// A point or a finished span. Only the recorder creates these references.
public struct TraceReference<Stage>: Hashable, Sendable {
    public let identity: TraceIdentity
}

/// A span is an open handle until its owner successfully finishes it.
public struct TraceSpan<Stage>: Hashable, Sendable {
    public let identity: TraceIdentity
}

/// A compact diagnostic fact. Categories are reviewed producer-local codes.
public struct TraceRecord: Sendable, Hashable {
    public enum Kind: Hashable, Sendable {
        case point, open, completed
    }

    public let identity: TraceIdentity
    public let start: SpecificationTracePosition
    /// Enclosing span at entry, independent of any handoff.
    public let parent: TraceIdentity?
    /// An explicit predecessor. Display order alone supplies no link.
    public let after: TraceIdentity?
    /// Approved site code. Zero is the default for unlabelled sites.
    public let site: UInt64
    /// Latest approved category observed for this occurrence.
    public internal(set) var category: UInt64
    /// Equal to start for a point and absent for unfinished spans.
    public internal(set) var end: SpecificationTracePosition?

    public var kind: Kind {
        guard let end else { return .open }
        return end == start ? .point : .completed
    }
}

/// An immutable prefix. A point is instantaneous. An open span has no end.
public struct TraceSnapshot: Sendable, Equatable {
    public let records: [TraceRecord]
    /// Failed insertions and completions prior to closure. Disabled writes are excluded.
    public let lossCount: Int
    public let isClosed: Bool
    public let isEnabled: Bool
}
