# Recognize missing observations

Handle diagnostic loss explicitly and interpret frozen snapshots within their actual limits.

## Writes have their own outcome

``TraceWrite`` is either `recorded(Value)` or `lost(TraceLoss)`. Its result is
separate from the result of the operation you instrument. `map` transforms only
a recorded value. `flatMap` runs a dependent diagnostic write only for a
recorded predecessor. Both preserve an existing loss without making another
recorder call. Use `fold` to handle both outcomes at an integration boundary.

```swift
import SpecificationTrace

enum Evaluation {}
enum Selection {}

let session = TraceSession(capacity: 1)
let writer = session.invocation()
let opened = writer.open(Evaluation.self)
let rejected = writer.point(Selection.self)
precondition(rejected == .lost(.capacity))
let finished = opened.flatMap { writer.finish($0, category: 2) }
precondition(finished.fold(recorded: { _ in true }, lost: { _ in false }))
let frozen = session.close()
precondition(frozen.records.count == 1 && frozen.lossCount == 1)
precondition(frozen.records[0].kind == .completed)
precondition(writer.point(Selection.self) == .lost(.closed))
precondition(session.close() == frozen)
print("Retained the completion after one capacity loss")
```

Capacity bounds retained records, not the number of writes or bytes allocated by
the entire application. Nonpositive capacity rejects every new record. A point
uses one slot, and an open span reserves its completion in the same slot.
The implementation checks capacity before reference validity on insertion.
The returned loss identifies the first condition it encountered.

## Interpret loss reasons

| Reason | Meaning |
| --- | --- |
| `disabled` | A disabled writer skipped recording and its `site`, `category`, and `at` autoclosures |
| `closed` | The owning session is frozen and remains unchanged by the attempt |
| `capacity` | No slot is available for a new point or span |
| `invalidReference` | A reference, owner, lifecycle state, or supplied timeline mark was invalid |
| `incomplete` | An explicit predecessor exists but has no recorded endpoint |
| `missing` | Available for an integration to represent an unavailable diagnostic endpoint. The session itself does not currently emit it |

The session and invocation loss counters count failed insertions and completions
before closure. They exclude disabled writes and writes rejected after closure.
A loss propagated by `flatMap` is not counted again. A caller-created
`TraceWrite.lost(.missing)` does not update a session counter either.

Disabled tracing avoids only the projection autoclosures exposed by the write
API. It does not skip computations performed before the call or direct calls
to `timeline.mark()`. Avoid deriving sensitive or expensive values before
checking whether you need them.

## Interpret absence cautiously

A record can be absent because the code did not instrument that boundary,
recording was disabled, a write was rejected, an earlier loss skipped dependent
writes, or the reader captured an earlier view. `lossCount == 0` does not prove
complete instrumentation. An open span means no completion was recorded in
that view. Distinguishing cancellation, a crash, or a failed business step requires
additional evidence.

Preserve each returned loss when that distinction matters. Compare the
snapshot's `isEnabled`, `isClosed`, and `lossCount` with the integration's
expected boundaries and independent domain evidence. An absent edge remains
unknown. Preserve that gap when interpreting category values and sequences.

``TraceSession/close()`` freezes all invocation views atomically. There is no
reopen or reset API. Create a new session for a new operation. A frozen view
cannot tell you how many writes were attempted after closure.

## See Also

- <doc:IdentityAndLinks>
- <doc:ClaimsAndPrivacy>
