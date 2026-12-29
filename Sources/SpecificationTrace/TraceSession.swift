import Foundation

/// One operation. Its lock protects the record table, closure and all loss counters.
/// Each point or span takes one slot. Finishing an existing span requires no new slot.
public final class TraceSession: @unchecked Sendable {
    public let timeline = SpecificationTraceTimeline()
    public let isEnabled: Bool

    private let lock = NSLock()
    private let capacity: Int
    private var records: [TraceIdentity: TraceRecord] = [:]
    // One start per slot and at most one completion per span.
    private var usedMarks: Set<UInt64> = []
    // A child can finish later, but it must enter before its parent's end.
    private var latestChildStart: [TraceIdentity: UInt64] = [:]
    private var lossCount = 0
    private var closed = false

    /// Nonpositive capacities reject all new records and count each attempted write.
    public init(capacity: Int = 1024) {
        self.capacity = max(0, capacity)
        isEnabled = true
    }

    private init() {
        capacity = 0
        isEnabled = false
    }

    /// Skip site, category and mark expressions. Disabled writes return a distinct loss.
    public static func disabled() -> TraceSession {
        TraceSession()
    }

    /// A fresh identity even for retries with the same inputs.
    public func invocation() -> TraceInvocation {
        TraceInvocation(session: self)
    }

    /// Read all invocations in display order while producers can continue writing.
    public func snapshot() -> TraceSnapshot {
        prefix()
    }

    /// Atomically freeze all invocations, including open spans and loss counts.
    /// Later writes return a loss without modifying the frozen view.
    @discardableResult
    public func close() -> TraceSnapshot {
        prefix(closing: true)
    }

    fileprivate func prefix(of invocation: TraceInvocation? = nil, closing: Bool = false) -> TraceSnapshot {
        lock.lock()
        if closing { closed = true }
        let snapshot = records
        let losses = invocation?.losses ?? lossCount
        let frozen = closed
        lock.unlock()

        let selected = snapshot.values.filter { record in
            invocation?.owns(record.identity) ?? true
        }
        return TraceSnapshot(
            records: selected.sorted { $0.start.sequence < $1.start.sequence },
            lossCount: losses, isClosed: frozen, isEnabled: isEnabled
        )
    }

    /// An explicit predecessor must exist in this session and have reached its endpoint.
    /// Nesting uses a separate link to an open span of this invocation.
    fileprivate func insert<Stage>(
        _ stage: Stage.Type, in invocation: TraceInvocation, point: Bool,
        parent: TraceIdentity?, after: TraceIdentity?, site: UInt64,
        category: UInt64, at position: SpecificationTracePosition?
    ) -> TraceWrite<TraceIdentity> {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return .lost(.closed) }
        guard records.count < capacity else { return loss(.capacity, in: invocation) }
        var lowerBound: UInt64 = 0
        if let parent {
            guard invocation.owns(parent), let enclosing = records[parent], enclosing.kind == .open else {
                return loss(.invalidReference, in: invocation)
            }
            lowerBound = enclosing.start.sequence
        }
        if let after {
            guard let predecessor = records[after] else { return loss(.invalidReference, in: invocation) }
            guard let end = predecessor.end else { return loss(.incomplete, in: invocation) }
            lowerBound = max(lowerBound, end.sequence)
        }
        let start = position ?? timeline.mark()
        guard claim(start, after: lowerBound) else { return loss(.invalidReference, in: invocation) }
        if let parent {
            latestChildStart[parent] = max(latestChildStart[parent] ?? 0, start.sequence)
        }
        let identity = TraceIdentity(stage, invocation: invocation.token)
        records[identity] = TraceRecord(
            identity: identity, start: start, parent: parent, after: after,
            site: site, category: category, end: point ? start : nil
        )
        return .recorded(identity)
    }

    fileprivate func complete(
        _ identity: TraceIdentity, in invocation: TraceInvocation, category: UInt64,
        at position: SpecificationTracePosition?
    ) -> TraceWrite<TraceIdentity> {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return .lost(.closed) }
        guard invocation.owns(identity), var record = records[identity], record.kind == .open else {
            return loss(.invalidReference, in: invocation)
        }
        let end = position ?? timeline.mark()
        guard claim(end, after: latestChildStart[identity] ?? record.start.sequence) else {
            return loss(.invalidReference, in: invocation)
        }
        latestChildStart[identity] = nil
        record.end = end
        record.category = category
        records[identity] = record
        return .recorded(identity)
    }

    private func claim(_ mark: SpecificationTracePosition, after minimum: UInt64) -> Bool {
        timeline.issued(mark) && mark.sequence > minimum && usedMarks.insert(mark.sequence).inserted
    }

    private func loss<Value>(_ reason: TraceLoss, in invocation: TraceInvocation) -> TraceWrite<Value> {
        lossCount += 1
        invocation.losses += 1
        return .lost(reason)
    }
}

/// A local writer. Its owning session protects the invocation's loss counter.
/// Pass a position only to mirror an existing mark from this same timeline.
public final class TraceInvocation: @unchecked Sendable {
    private let session: TraceSession
    fileprivate let token = TraceToken()
    fileprivate var losses = 0

    fileprivate init(session: TraceSession) {
        self.session = session
    }

    public var timeline: SpecificationTraceTimeline { session.timeline }
    public var isEnabled: Bool { session.isEnabled }

    /// Test exact invocation membership, including the operation scope.
    public func owns(_ identity: TraceIdentity) -> Bool {
        token === identity.invocation
    }

    /// Read just this invocation's records and losses without closing the operation.
    public func snapshot() -> TraceSnapshot {
        session.prefix(of: self)
    }

    /// Attach a point to an open local parent or an explicit completed predecessor.
    /// A predecessor may come from another invocation of the same operation.
    @discardableResult
    public func point<Stage>(
        _ stage: Stage.Type, parent: TraceIdentity? = nil, site: @autoclosure () -> UInt64 = 0,
        category: @autoclosure () -> UInt64 = 0, after: TraceIdentity? = nil,
        at position: @autoclosure () -> SpecificationTracePosition? = nil
    ) -> TraceWrite<TraceReference<Stage>> {
        guard isEnabled else { return .lost(.disabled) }
        return session.insert(
            stage, in: self, point: true, parent: parent, after: after,
            site: site(), category: category(), at: position()
        ).map(TraceReference.init)
    }

    /// Open a root or child. The parent must be open when the child starts.
    /// Siblings may overlap and already-started children may outlive their parent.
    public func open<Stage>(
        _ stage: Stage.Type, parent: TraceSpan<Stage>? = nil,
        site: @autoclosure () -> UInt64 = 0, category: @autoclosure () -> UInt64 = 0,
        at position: @autoclosure () -> SpecificationTracePosition? = nil
    ) -> TraceWrite<TraceSpan<Stage>> {
        guard isEnabled else { return .lost(.disabled) }
        return session.insert(
            stage, in: self, point: false, parent: parent?.identity, after: nil,
            site: site(), category: category(), at: position()
        ).map(TraceSpan.init)
    }

    /// Finish this invocation's span once, retaining its original site and start.
    /// Completing a parent leaves each child's status independent.
    @discardableResult
    public func finish<Stage>(
        _ span: TraceSpan<Stage>, category: @autoclosure () -> UInt64 = 0,
        at position: @autoclosure () -> SpecificationTracePosition? = nil
    ) -> TraceWrite<TraceReference<Stage>> {
        guard isEnabled else { return .lost(.disabled) }
        return session.complete(
            span.identity, in: self, category: category(), at: position()
        ).map(TraceReference.init)
    }
}
