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

## Documentation

The DocC catalog includes a guided first operation and focused articles:

- [Record your first operation](Sources/SpecificationTrace/Documentation.docc/GettingStarted.md)
- [Distinguish occurrences and follow links](Sources/SpecificationTrace/Documentation.docc/IdentityAndLinks.md)
- [Observe overlapping work](Sources/SpecificationTrace/Documentation.docc/SpansAndConcurrency.md)
- [Recognize missing observations](Sources/SpecificationTrace/Documentation.docc/LossAndClosure.md)
- [Keep native histories and shared diagnostics distinct](Sources/SpecificationTrace/Documentation.docc/LegacyAdapters.md)
- [Define diagnostic claims and privacy boundaries](Sources/SpecificationTrace/Documentation.docc/ClaimsAndPrivacy.md)

### Build locally

Use macOS with a Swift 6.1-or-later Xcode toolchain that supplies `docc` through
`xcrun`, and Python 3.9 or later. No DocC plugin or package dependency is needed.
Choose a new or empty output directory outside the checkout. All generated
SwiftPM products, temporary files, and module caches go there. The script refuses
nonempty output directories and never removes existing files. Set `TMPDIR` to
your preferred output volume before using `mktemp` if needed.

```sh
BUILD_ROOT="$(mktemp -d)"
python3 scripts/build-documentation.py \
  --build-root "$BUILD_ROOT" \
  --cache-path "${TMPDIR:-/tmp}/specificationtrace-swiftpm-cache"
```

The script builds only `--target SpecificationTrace` and extracts that module's
public graph with `swift symbolgraph-extract`, then runs the toolchain's
`docc convert --warnings-as-errors --transform-for-static-hosting
--hosting-base-path SpecificationTrace`. It verifies rendered local topic
links, routes, and static resource paths, then compiles and runs every Swift
code block in this README and the catalog as separate public-module consumers.
The package manifest remains unchanged and has zero SwiftPM dependencies.

The resulting `site` directory is a static Pages artifact. To preview its
`/SpecificationTrace/` base path, create a separate preview root and place a
symlink named `SpecificationTrace` there pointing to the generated `site`.
Serve that preview root with `python3 -m http.server 8000 --directory <preview-root>`
and open `http://localhost:8000/SpecificationTrace/`.

The documentation workflow builds and verifies pull requests. Only `main`
pushes or a manual run on `main` can upload and deploy the Pages artifact;
deployment permissions are confined to the deploy job. Publishing also requires
the repository's Pages source to be configured for GitHub Actions. A successful
local or PR build alone does not establish that a public site is deployed.

Run `swift test -j 4` for library tests. See [LICENSE](LICENSE) and
[NOTICE](NOTICE) for terms and source origins.
