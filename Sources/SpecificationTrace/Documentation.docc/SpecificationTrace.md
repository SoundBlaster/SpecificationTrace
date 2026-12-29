# ``SpecificationTrace``

Follow the result of a Swift rule to the call that received it, even when two results are equal.

## Overview

SpecificationTrace is a Swift tools 6.1 library with no package dependencies.
Use one ``TraceSession`` for a bounded operation and one ``TraceInvocation``
for each producer or retry. A shared snapshot combines their observations
without storing business values, error messages, or stage names.

Start with <doc:GettingStarted> to record an evaluation, its selection, and a
consumer's use. Continue with <doc:IdentityAndLinks> to distinguish equal
results and follow the exact recorded predecessor.

The library records what your instrumentation submits. Claims about delivery,
side effects, or admission require observations and domain checks at those
boundaries. Keep those checks and their evidence independent of diagnostic
success. See <doc:ClaimsAndPrivacy>.

## Topics

### First operation

- <doc:GettingStarted>
- ``TraceSession``
- ``TraceInvocation``
- ``TraceWrite``

### Interpreting observations

- <doc:IdentityAndLinks>
- <doc:SpansAndConcurrency>
- <doc:LossAndClosure>
- <doc:ClaimsAndPrivacy>
- ``TraceIdentity``
- ``TraceReference``
- ``TraceSpan``
- ``TraceRecord``
- ``TraceSnapshot``
- ``TraceLoss``

### Adapting existing producers

- <doc:LegacyAdapters>
- ``SpecificationTraceTimeline``
- ``SpecificationTracePosition``
- ``TraceSpans``
- ``TracePoints``
- ``TraceOrder``

## See Also

- [Source and build instructions](https://github.com/SoundBlaster/SpecificationTrace)
- [SpecificationCore](https://github.com/SoundBlaster/SpecificationCore)
