# Record your first operation

Connect an evaluation, a selection, and a consumer while keeping the business result independent.

## Create an operation and its writers

Add the `SpecificationTrace` library product to a Swift package using Swift
tools 6.1 or later, then import the module. The manifest declares macOS 10.15,
iOS 13, watchOS 6, and tvOS 13 minimum versions. The package has no external
SwiftPM dependencies.

This complete example uses three empty types as stage markers. The category
numbers use a small codebook reviewed by the application. Here, `2` means the evaluation
returned true and `1` identifies the selected branch. The library does not
assign these meanings.

```swift
import SpecificationTrace

enum Evaluation {}
enum Selection {}
enum Use {}

func evaluate(_ age: Int) -> Bool { age >= 18 }
func consume(_ permitted: Bool) -> String { permitted ? "accepted" : "rejected" }

let operation = TraceSession(capacity: 8)
let producer = operation.invocation()
let consumer = operation.invocation()

let opened = producer.open(Evaluation.self, site: 7)
let allowed = evaluate(21)
let evaluated = opened.flatMap { span in
    producer.finish(span, category: allowed ? 2 : 1)
}
let selected = evaluated.flatMap { evaluation in
    producer.point(Selection.self, category: 1, after: evaluation.identity)
}

// Carry `allowed` and `selected` together to the actual consumer boundary.
let consumedValue = consume(allowed)
let used = selected.flatMap { selection in
    consumer.point(Use.self, category: consumedValue == "accepted" ? 2 : 1,
                   after: selection.identity)
}
let recordedUse = used.fold(recorded: { _ in true }, lost: { _ in false })
let snapshot = operation.close()

precondition(allowed && consumedValue == "accepted")
precondition(recordedUse)
precondition(snapshot.records.map(\.kind) == [.completed, .point, .point])
precondition(snapshot.lossCount == 0 && snapshot.isClosed)
print("Recorded 3 observations for \(allowed)")
```

Expected output is `Recorded 3 observations for true`. An open span and
its completion occupy one slot. Completion retains the original identity,
site, and start position, and updates its category and end position.

The preconditions above verify this demonstration's expected trace. In a real
application, keep domain work outside ``TraceWrite/flatMap(_:)``. That closure
runs only when the preceding diagnostic write was recorded. Trace loss must
not accidentally skip a business action or replace its result.

## Read the result precisely

Each ``TraceRecord`` has a stage identity, a producer identity, and optional
`parent` and `after` links. Stage markers label kinds of observation. Numeric
categories describe approved outcomes. Exact identities distinguish occurrences.
Use <doc:IdentityAndLinks> to reconstruct the explicit chain.

``TraceSession/close()`` freezes all writers in the operation. Close only after
the work you intend to observe has joined. A premature close rejects later
observations. A snapshot taken with ``TraceSession/snapshot()`` leaves writers
active. See <doc:LossAndClosure> for partial and missing observations.

## See Also

- <doc:SpansAndConcurrency>
- <doc:ClaimsAndPrivacy>
