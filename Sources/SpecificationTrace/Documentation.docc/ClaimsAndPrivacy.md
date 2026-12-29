# Define diagnostic claims and privacy boundaries

Limit conclusions to the observation that was actually recorded and review every exported projection.

## What a shared record establishes

A successful write establishes that this session accepted a compact diagnostic
occurrence, with the supplied stage marker, approved numeric codes, and valid
local references at that recording boundary. A successful completion updates
that span's endpoint. A linked point establishes the explicit predecessor your
instrumentation provided.

The session does not evaluate a rule, perform a selection, send a message,
deliver it, apply a state change, or check an admission policy. Recording at
one of those boundaries is the integration's responsibility. A producer's
successful send observation alone cannot establish that a consumer read or
applied the same business value. Instrument the read and application boundaries
and verify their domain facts separately.

## Preserve independent evidence

Keep business values, authoritative journals, state assertions, and delivery
checks independent of diagnostic success. State a claim together with its
scope. Identify the operation, invocation, stage, boundary, view, and any observed loss.
Two identical result codes do not identify the same evaluation. A matching
sequence number in another session does not extend the scope.

The library has no persistence, transport, export schema, signature, tamper
evidence, or automatic completeness check. Its in-memory identities should not
be presented as durable audit identifiers. If you add an exporter, define a
separate format and retention policy, preserve exact edges, and state which
observations were unavailable. Do not elevate that export into proof of domain
correctness without independent verification.

## Review numeric projections

The shared record stores opaque identities, positions, `parent` and `after`,
and numeric `site` and `category` fields. It does not store a stage type's name
or a business value. This reduces accidental payload capture, but numbers can
still encode personal or sensitive information.

Use a reviewed, finite codebook for sites and categories. Avoid user IDs,
path-derived codes, hashes of secrets, arbitrary error text mapped to numbers,
and other unreviewed payload projections. Timing, record volume, and the shape
of a graph can themselves disclose behavior. Apply appropriate access and
retention rules to snapshots and exports.

Disabled writers skip their projection autoclosures, but existing native
``TraceSpans`` and ``TracePoints`` recorders have their own storage. Disabling
the shared session does not disable those recorders or erase anything already
retained elsewhere. See <doc:LegacyAdapters>.

## See Also

- <doc:LossAndClosure>
- <doc:IdentityAndLinks>
