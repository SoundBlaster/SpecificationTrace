# Distinguish occurrences and follow links

Use exact identities and explicit predecessors to interpret equal results without inventing a handoff.

## Equal values can describe different occurrences

Two retries can return the same value at the same site and category. They are
still different occurrences. ``TraceIdentity`` retains opaque in-memory tokens.
Its equality and hashing distinguish the occurrence and its invocation for the
lifetime of those tokens. Persistence and transport require an application-owned format.

Use ``TraceInvocation/owns(_:)`` to check the expected writer and
``TraceIdentity/is(_:)`` to check the expected stage without exposing a type
name. Keep the relevant writer or another application-owned association when
those checks matter. A snapshot retains the opaque identities.

```swift
import SpecificationTrace

enum Selection {}
enum Use {}

func recorded<T>(_ write: TraceWrite<T>) -> T? {
    write.fold(recorded: { $0 }, lost: { _ in nil })
}

let session = TraceSession(capacity: 4)
let firstAttempt = session.invocation()
let retry = session.invocation()
let consumer = session.invocation()
let first = recorded(firstAttempt.point(Selection.self, site: 7, category: 2))!
let second = recorded(retry.point(Selection.self, site: 7, category: 2))!
let use = recorded(consumer.point(Use.self, after: second.identity))!
let snapshot = session.close()

precondition(first.identity != second.identity)
precondition(firstAttempt.owns(first.identity))
precondition(!firstAttempt.owns(second.identity))
precondition(retry.owns(second.identity) && second.identity.is(Selection.self))

let byID = Dictionary(uniqueKeysWithValues:
    snapshot.records.map { ($0.identity, $0) })
let usedRecord = byID[use.identity]!
let predecessor = usedRecord.after.flatMap { byID[$0] }
precondition(predecessor?.identity == second.identity)
precondition(predecessor?.identity != first.identity)
print("use refers to the retry")
```

The forced unwraps are limited to this controlled demonstration with sufficient
capacity. Production readers must handle a missing value through
``TraceWrite/fold(recorded:lost:)`` and preserve the loss. See <doc:LossAndClosure>.

## Keep nesting separate from handoff

| Field | Recorded relationship | Admission condition |
| --- | --- | --- |
| `parent` | Enclosing span when a child starts | An open span owned by the same invocation |
| `after` | Explicit predecessor supplied by the producer | A point or completed span in the same session |
| `start.sequence` | Local display position | A unique mark issued by the same timeline |

An `after` link can cross invocations within one session. A reference from
another session is rejected. A predecessor that is still open yields
``TraceLoss/incomplete``. ``TraceInvocation/open(_:parent:site:category:at:)``
takes a parent span with the same generic stage type. A point's `parent` takes
an identity and can use a different stage.

Sequence proximity, equal categories, elapsed times, and matching stage types
do not create links. A sorting operation cannot reconstruct a missing edge.
An explicit edge records the reference your code supplied. Verifying that the
associated business payload arrived unchanged requires a separate domain check.

## Preserve identity at the boundary

Carry the business result and its `TraceWrite<TraceReference<Stage>>` together
across a suspension or queue. Record the consumer observation at the boundary
you actually intend to describe. To investigate delivery separately from
application, instrument both places explicitly. The library does not propagate
an ID through an arbitrary transport or infer a consumer event from a producer's
return value.

When exporting, define an application-owned scope and local ID mapping for the
selected snapshot. Preserve each identity and edge consistently within that
export. Do not substitute sequence numbers as persistent identities or join
unrelated sessions because their numeric fields match.

## See Also

- <doc:GettingStarted>
- <doc:LegacyAdapters>
- <doc:ClaimsAndPrivacy>
