# Keep native histories and shared diagnostics distinct

Adapt existing producer recorders through one timeline while preserving the ownership and limits of each view.

## Choose the appropriate storage

| API | Purpose | Retention and interpretation |
| --- | --- | --- |
| ``TraceSession`` | Bounded shared operation with identities and validated links | One slot per point or span, with explicit closure and losses |
| ``TraceSpans`` | Existing producer's completed event history | Producer-local IDs, retained for the recorder lifetime without a session capacity bound |
| ``TracePoints`` | Existing producer's point history | Generic events retained in timeline-mark order without a session capacity bound |
| ``TraceOrder`` | Display merge of positioned native events | Caller supplies one timeline. This view omits unpositioned events |

Native recorders accept generic `Sendable` events. Those payloads can contain
arbitrary application data, so their privacy properties differ from the compact
shared ``TraceRecord``. Keep native recorders private to the intended producer
or invocation, and audit their payloads independently.

``TraceSpans/reserve()`` allocates a local ID at entry. `append(_:id:)` publishes
the completed event under that ID. Its `events` property sorts by reservation
ID. Appending again to the same ID replaces the event. Producers manage this
storage independently of the shared session's finish-once contract.
Without a timeline, reservation positions and `mark()` are `nil`.

## Mirror one real mark

Use `at:` only to mirror a mark actually issued by the shared session's timeline.
This complete example records a native point and a corresponding compact shared
observation at the same display position.

```swift
import SpecificationTrace

enum Checkpoint {}
struct NativePoint: Sendable {
    let position: SpecificationTracePosition
    let approvedCode: UInt64
}

let session = TraceSession(capacity: 2)
let writer = session.invocation()
let native = TracePoints<NativePoint>(timeline: session.timeline)
let event = native.record { NativePoint(position: $0, approvedCode: 3) }
let mirrored = writer.point(Checkpoint.self, category: event.approvedCode,
                            at: event.position)
precondition(mirrored.fold(recorded: { _ in true }, lost: { _ in false }))
precondition(writer.point(Checkpoint.self, at: event.position)
             == .lost(.invalidReference))

let displayCopy = SpecificationTracePosition(
    sequence: event.position.sequence,
    elapsedNanoseconds: event.position.elapsedNanoseconds)
precondition(displayCopy == event.position)
precondition(writer.point(Checkpoint.self, at: displayCopy)
             == .lost(.invalidReference))
let snapshot = session.close()
precondition(native.events.count == 1 && snapshot.records.count == 1)
print("native event and shared mirror retained separately")
```

A mark can be claimed by a shared record boundary only once. A foreign
timeline's mark, a reused mark, or a reconstructed display position is rejected.
`SpecificationTracePosition` equality compares display numbers. Recording
authority comes from the original timeline-issued mark. A supplied start or end must also be later than the
relevant parent, predecessor, or already-started children.

## Merge for display only

``TraceOrder/merge(_:_:by:)`` projects positions once, omits entries with no
position, and sorts the rest by sequence. It does not validate timeline
membership, create `parent` or `after` links, deduplicate mirrored records, or
apply the shared session's capacity limit. Supply records from one timeline.
Keep unpositioned evaluations in their native view rather than inventing marks.

Do not treat a populated native history as proof that a corresponding shared
write succeeded. Likewise, a compact shared mirror does not contain the native
event's full business result. Retain and check the actual `TraceWrite` returned
by the adapter.

## See Also

- <doc:IdentityAndLinks>
- <doc:LossAndClosure>
- <doc:ClaimsAndPrivacy>
