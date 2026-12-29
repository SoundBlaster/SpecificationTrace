// Modified from SpecificationCore and SwiftDecision. See NOTICE for attribution.
import Foundation

/// Private producer storage for legacy events, including unpositioned evaluations.
/// The lock protects both ID allocation and completed events.
public final class TraceSpans<Event: Sendable>: @unchecked Sendable {
    private let timeline: SpecificationTraceTimeline?
    private let lock = NSLock()
    private var nextID = 0
    private var completed: [Int: Event] = [:]

    public init(timeline: SpecificationTraceTimeline? = nil) {
        self.timeline = timeline
    }

    /// Allocate the recorder-local ID at entry, independently of completion order.
    public func reserve() -> (id: Int, startUptimeNanoseconds: UInt64, position: SpecificationTracePosition?) {
        lock.lock()
        defer { lock.unlock() }
        nextID += 1
        return (nextID, SpecificationTraceTimeline.uptimeNanoseconds, mark())
    }

    /// Record the other boundary when the producer uses a timeline.
    public func mark() -> SpecificationTracePosition? {
        timeline?.mark()
    }

    /// Publish a completed event under its reserved ID.
    public func append(_ event: Event, id: Int) {
        lock.lock()
        let previous = completed.updateValue(event, forKey: id)
        lock.unlock()
        withExtendedLifetime(previous) {}
    }

    /// A completed-event snapshot in local ID order.
    public var events: [Event] {
        lock.lock()
        let snapshot = completed
        lock.unlock()
        return snapshot.sorted { $0.key < $1.key }.map(\.value)
    }
}

/// Invocation-local producer data. Construct events outside the storage lock.
public final class TracePoints<Event: Sendable>: @unchecked Sendable {
    private let timeline: SpecificationTraceTimeline
    private let lock = NSLock()
    private var stored: [(UInt64, Event)] = []

    public init(timeline: SpecificationTraceTimeline) {
        self.timeline = timeline
    }

    /// Construct and retain a point, returning the same value to the producer.
    @discardableResult
    public func record(_ event: (SpecificationTracePosition) -> Event) -> Event {
        let position = timeline.mark()
        let value = event(position)
        lock.lock()
        stored.append((position.sequence, value))
        lock.unlock()
        return value
    }

    /// A point snapshot in mark order, including concurrent submissions.
    public var events: [Event] {
        lock.lock()
        let snapshot = stored
        lock.unlock()
        return snapshot.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

/// Display order for records on the same timeline. Unpositioned events stay in their native view.
public enum TraceOrder {
    /// Project each position once and merge by point or span start.
    public static func merge<Record>(
        _ points: [Record], _ spans: [Record], by position: (Record) -> SpecificationTracePosition?
    ) -> [Record] {
        (points + spans).compactMap { record in
            position(record).map { ($0.sequence, record) }
        }.sorted { $0.0 < $1.0 }.map(\.1)
    }
}
