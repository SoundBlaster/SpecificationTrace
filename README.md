# SpecificationTrace

Operation-local Swift diagnostics for rule evaluations, selections and handoffs.
The SwiftPM library uses Swift tools 6.1 and has zero package dependencies.

```swift
import SpecificationTrace

enum Evaluation {}
enum Resolution {}
enum Use {}

let operation = TraceSession(capacity: 64)
let producer = operation.invocation()
let consumer = operation.invocation()
let result = producer.open(Evaluation.self, site: 7).flatMap { span in
    producer.finish(span, category: 2)
}
let origin = result.flatMap { rule in
    producer.point(Resolution.self, category: 1, after: rule.identity)
}
let use = origin.flatMap { selection in
    consumer.point(Use.self, after: selection.identity)
}
let frozen = operation.close()
```

Keep the business value and its `TraceWrite` together across suspension.
Run domain work and independent journal checks regardless of diagnostic loss.
Use `flatMap` for dependent diagnostic writes and `fold` to handle both
outcomes. Pass approved numeric site and category codes only.

Each invocation has its own identity. Check `owns(_:)` against the expected
producer and `is(_:)` against the expected stage. Use `parent` for nesting
and `after` for an explicit handoff. Sequence orders local display only.
An open parent can admit overlapping children. Its completion leaves those
children free to finish until the owner closes the session.

One slot holds a point or both boundaries of a span. A full session rejects
new entries while allowing completion. `snapshot()` captures a prefix.
`close()` freezes the operation and returns any open spans as observed.
Writers then receive `.lost(.closed)`. `TraceSession.disabled()` skips
projection expressions and reports `.lost(.disabled)`.

The producer-local `TraceSpans` and `TracePoints` preserve existing native
event histories for the lifetime of their recorder. Keep these private to
an invocation when sharing a bounded session. `TraceOrder.merge` includes
positioned entries from one timeline. An adapter can mirror a mark from
that timeline once via `at:`. A display position reconstructed from numbers
has no recording authority.

Run `swift test -j 4`. See [LICENSE](LICENSE) and [NOTICE](NOTICE) for terms
and source origins.
