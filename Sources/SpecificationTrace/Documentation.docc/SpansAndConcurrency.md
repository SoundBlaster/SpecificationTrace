# Observe overlapping work

Model span boundaries and concurrent invocations without treating display order as an execution dependency.

## A child can outlive its parent

``TraceInvocation/open(_:parent:site:category:at:)`` creates an open span. Its
owner may finish it once. Another invocation cannot complete that handle.
Children must start while the parent is open, but completion of a parent does
not complete or cancel its children. Siblings can overlap.

```swift
import SpecificationTrace

enum Work {}

let session = TraceSession(capacity: 2)
let writer = session.invocation()
let outer = writer.open(Work.self)
let inner = outer.flatMap { writer.open(Work.self, parent: $0) }
let outerDone = outer.flatMap { writer.finish($0, category: 1) }
let innerDone = inner.flatMap { writer.finish($0, category: 2) }
let snapshot = session.close()

precondition(outerDone.fold(recorded: { _ in true }, lost: { _ in false }))
precondition(innerDone.fold(recorded: { _ in true }, lost: { _ in false }))
precondition(snapshot.records.map(\.kind) == [.completed, .completed])
precondition(snapshot.records[1].parent == snapshot.records[0].identity)
precondition(snapshot.records[0].end!.sequence < snapshot.records[1].end!.sequence)
print("child finished after parent")
```

Each span uses one slot even after it finishes. A full session still permits
valid completion of existing spans. Closing the session with unfinished spans
retains them with `kind == .open` and `end == nil`.

## Join producers before closing

Sessions, writers, snapshots, and the diagnostic handles are `Sendable`.
The session lock serializes record-table updates, closure, and loss counters.
The timeline lock serializes allocation of sequence and elapsed-time readings.
These locks do not protect your business state or make two separate writes one
atomic operation.

This complete asynchronous example allows arbitrary interleaving of two
writers, but preserves each explicit selection-to-use edge.

```swift
import SpecificationTrace

enum Selection {}
enum Use {}

@main
struct ConcurrentExample {
    static func main() async {
        let session = TraceSession(capacity: 4)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<2 {
                group.addTask {
                    let writer = session.invocation()
                    _ = writer.point(Selection.self).flatMap {
                        writer.point(Use.self, after: $0.identity)
                    }
                }
            }
        }
        let snapshot = session.close()
        precondition(snapshot.records.count == 4 && snapshot.lossCount == 0)
        precondition(Set(snapshot.records.map(\.identity)).count == 4)
        precondition(snapshot.records.filter { $0.after != nil }.count == 2)
        print("Recorded 2 explicit edges from 2 writers")
    }
}
```

A snapshot is an immutable view of records and counters captured under the
session lock. It may contain open spans, and subsequent snapshots can differ.
An adapter can submit an earlier reserved timeline mark later. Smaller sequence
numbers can therefore appear in later snapshots. Sequence orders the currently
observed records by their start. Span completion order can be different.

`site`, `category`, and `at` projection expressions execute outside the session
lock for enabled writers. Keep them cheap and free of required business effects.
A concurrent close can occur between projection and insertion. Close and writes
are serialized, but which wins depends on scheduling.

## See Also

- <doc:LossAndClosure>
- <doc:LegacyAdapters>
