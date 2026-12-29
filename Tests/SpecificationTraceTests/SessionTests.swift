import SpecificationTrace
import Testing

private enum Evaluation {}
private enum Selection {}
private enum Use {}

extension TraceWrite {
    var value: Value? {
        fold(recorded: { $0 }, lost: { _ in nil })
    }
}

@Test func spansAndExplicitHandoffs() throws {
    let session = TraceSession()
    let producer = session.invocation()
    let consumer = session.invocation()
    let outer = try #require(producer.open(Evaluation.self, site: 12).value)
    let inner = try #require(producer.open(Evaluation.self, parent: outer).value)
    #expect(producer.point(Selection.self, after: outer.identity) == .lost(.incomplete))
    let prefix = producer.snapshot()
    let check = try #require(producer.finish(inner, category: 3).value)
    let chosen = try #require(producer.point(Selection.self, after: check.identity).value)
    let used = try #require(consumer.point(Use.self, after: chosen.identity).value)
    #expect(consumer.finish(outer) == .lost(.invalidReference))
    let result = try #require(producer.finish(outer, category: 4).value)
    #expect(producer.finish(outer) == .lost(.invalidReference))
    #expect(result.identity == outer.identity)
    #expect(prefix.records.map(\.kind) == [.open, .open])
    #expect(producer.snapshot().records.map(\.identity) == [outer.identity, inner.identity, chosen.identity])
    #expect(consumer.snapshot().records.map(\.identity) == [used.identity])
    let all = session.close()
    #expect(all.records.map(\.kind) == [.completed, .completed, .point, .point])
    #expect(all.records[0].site == 12)
    #expect(all.records[0].category == 4)
    #expect(all.records[1].parent == outer.identity)
    #expect(all.records[2].after == check.identity)
    #expect(all.records[3].after == chosen.identity)
    #expect(all.records[0].end?.sequence == 6)
    #expect(all.records[1].end?.sequence == 3)
    #expect(used.identity.is(Use.self))
    #expect(!used.identity.is(Selection.self))
}

@Test func boundedPrefixAndClosure() throws {
    let session = TraceSession(capacity: 2)
    let producer = session.invocation()
    let pending = try #require(producer.open(Evaluation.self).value)
    let full = try #require(producer.open(Evaluation.self).value)
    #expect(producer.point(Selection.self) == .lost(.capacity))
    #expect(producer.finish(full).value != nil)
    let snapshot = session.close()
    #expect(snapshot.lossCount == 1)
    #expect(snapshot.isClosed)
    #expect(snapshot.records.map(\.kind) == [.open, .completed])
    #expect(producer.finish(pending) == .lost(.closed))
    #expect(session.invocation().point(Use.self) == .lost(.closed))
    #expect(snapshot == session.close())
}

@Test func disabledSkipsProjection() {
    let session = TraceSession.disabled()
    var calls = 0
    func project() -> UInt64 {
        calls += 1
        return 42
    }
    let writer = session.invocation()
    #expect(writer.point(Selection.self, site: project(), category: project(), at: writer.timeline.mark()) == .lost(.disabled))
    #expect(writer.timeline.mark().sequence == 1)
    #expect(session.invocation().open(Evaluation.self, category: project()) == .lost(.disabled))
    #expect(calls == 0)
    #expect(!session.close().isEnabled)
    #expect(session.snapshot().lossCount == 0)
}

@Test func foreignScopeAndRetries() throws {
    let operation = TraceSession()
    let attempt = operation.invocation()
    let retry = operation.invocation()
    let first = try #require(attempt.point(Selection.self).value)
    let second = try #require(retry.point(Selection.self).value)
    #expect(first != second)
    #expect(!attempt.owns(second.identity))
    let other = TraceSession()
    let foreign = other.invocation()
    #expect(foreign.point(Use.self, after: first.identity) == .lost(.invalidReference))
    #expect(other.snapshot().lossCount == 1)
    #expect(operation.snapshot().lossCount == 0)
}

@Test func concurrentInvocations() async {
    let session = TraceSession(capacity: 128)
    await withTaskGroup(of: TraceSnapshot.self) { group in
        for _ in 0..<64 {
            group.addTask {
                let writer = session.invocation()
                _ = writer.point(Selection.self).flatMap { writer.point(Use.self, after: $0.identity) }
                return writer.snapshot()
            }
        }
        for await prefix in group {
            #expect(prefix.records.count == 2)
            #expect(prefix.records.last?.after == prefix.records.first?.identity)
        }
    }
    let records = session.close().records
    #expect(Set(records.map(\.identity)).count == 128)
    #expect(records.map(\.start.sequence) == Array(1...128).map(UInt64.init))
    #expect(records.map(\.start.elapsedNanoseconds) == records.map(\.start.elapsedNanoseconds).sorted())
}
