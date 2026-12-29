import SpecificationTrace
import Testing

private enum Rule {}
private enum Skipped {}
private enum Checkpoint {}

@Test func mirroredMarksRequireProvenance() throws {
    let session = TraceSession(capacity: 2)
    let writer = session.invocation()
    let mark = writer.timeline.mark()
    let foreign = SpecificationTraceTimeline().mark()
    let display = SpecificationTracePosition(sequence: mark.sequence, elapsedNanoseconds: mark.elapsedNanoseconds)
    #expect(foreign.sequence == mark.sequence)
    #expect(Set([mark, display]).count == 1)
    #expect(writer.point(Checkpoint.self, at: foreign) == .lost(.invalidReference))
    #expect(writer.point(Checkpoint.self, at: display) == .lost(.invalidReference))
    let first = try #require(writer.point(Checkpoint.self, at: mark).value)
    #expect(session.invocation().open(Rule.self, at: mark) == .lost(.invalidReference))
    let outer = try #require(writer.open(Rule.self).value)
    #expect(writer.finish(outer, at: mark) == .lost(.invalidReference))
    #expect(writer.finish(outer).value != nil)
    #expect(writer.point(Checkpoint.self, after: first.identity) == .lost(.capacity))
    #expect(session.close().records.count == 2)
    #expect(session.snapshot().lossCount == 5)
}

@Test func linksRequireLocalPrecedingMarks() throws {
    let session = TraceSession()
    let writer = session.invocation()
    let before = writer.timeline.mark()
    let root = try #require(writer.open(Rule.self).value)
    #expect(writer.point(Skipped.self, parent: root.identity, at: before) == .lost(.invalidReference))
    let skipped = try #require(writer.point(Skipped.self, parent: root.identity).value)
    let during = writer.timeline.mark()
    let done = try #require(writer.finish(root).value)
    #expect(writer.point(Checkpoint.self, after: done.identity, at: during) == .lost(.invalidReference))
    #expect(writer.point(Skipped.self, parent: root.identity) == .lost(.invalidReference))
    // A concurrent independent producer can publish a previously reserved mark later.
    let independent = try #require(session.invocation().point(Checkpoint.self, at: before).value)
    let records = session.close().records
    #expect(records.map(\.identity) == [independent.identity, root.identity, skipped.identity])
    #expect(records[2].parent == root.identity)
    #expect(records[2].after == nil)
}

@Test func nativeViewsStaySeparate() throws {
    let session = TraceSession(capacity: 0)
    let spans = TraceSpans<SpecificationTracePosition>(timeline: session.timeline)
    let points = TracePoints<SpecificationTracePosition>(timeline: session.timeline)
    let outer = spans.reserve()
    let point = points.record { $0 }
    let inner = spans.reserve()
    spans.append(try #require(inner.position), id: inner.id)
    spans.append(try #require(outer.position), id: outer.id)
    #expect(spans.events.map(\.sequence) == [1, 3])
    #expect(points.events == [point])
    let ordered = TraceOrder.merge(points.events, spans.events, by: { $0 })
    #expect(ordered.map(\.sequence) == [1, 2, 3])
    let standalone = TraceSpans<Int>()
    #expect(standalone.reserve().position == nil)
    #expect(standalone.mark() == nil)
    let legacy: [SpecificationTracePosition?] = [nil, outer.position]
    #expect(TraceOrder.merge([point], legacy, by: { $0 }) == [outer.position, point])
    #expect(session.invocation().point(Checkpoint.self) == .lost(.capacity))
    #expect(session.close().records.isEmpty)
}

@Test func mirroredMarkCanBeClaimedOnlyOnce() async {
    let session = TraceSession()
    let same = session.timeline.mark()
    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<32 {
            group.addTask {
                session.invocation().point(Checkpoint.self, at: same)
            }
        }
    }
    let frozen = session.close()
    #expect(frozen.records.count == 1)
    #expect(frozen.lossCount == 31)
}

@Test func childMayOutliveParent() throws {
    let session = TraceSession()
    let writer = session.invocation()
    let parent = try #require(writer.open(Rule.self).value)
    let premature = writer.timeline.mark()
    let child = try #require(writer.open(Rule.self, parent: parent).value)
    #expect(writer.finish(parent, at: premature) == .lost(.invalidReference))
    #expect(writer.finish(parent).value != nil)
    #expect(writer.open(Rule.self, parent: parent) == .lost(.invalidReference))
    #expect(writer.finish(child).value != nil)
    let records = session.close().records
    #expect(records.map(\.end?.sequence) == [4, 5])
    #expect(records[1].parent == parent.identity)
}
