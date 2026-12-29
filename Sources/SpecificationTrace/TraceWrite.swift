/// Reasons a diagnostic endpoint is unavailable. The producer keeps its own result.
public enum TraceLoss: Sendable, Hashable {
    case disabled
    case closed
    case capacity
    case invalidReference
    case missing
    case incomplete
}

/// Diagnostics have a separate success path from the producer's business result.
public enum TraceWrite<Value: Sendable>: Sendable {
    case recorded(Value)
    case lost(TraceLoss)

    /// Consume both outcomes explicitly at a boundary.
    public func fold<Result>(recorded: (Value) -> Result, lost: (TraceLoss) -> Result) -> Result {
        switch self {
        case .recorded(let value): recorded(value)
        case .lost(let reason): lost(reason)
        }
    }

    /// Transform a recorded value while preserving any loss.
    public func map<Next: Sendable>(_ transform: (Value) -> Next) -> TraceWrite<Next> {
        flatMap { .recorded(transform($0)) }
    }

    /// Execute a dependent write only for a recorded predecessor.
    public func flatMap<Next: Sendable>(_ transform: (Value) -> TraceWrite<Next>) -> TraceWrite<Next> {
        switch self {
        case .recorded(let value): transform(value)
        case .lost(let reason): .lost(reason)
        }
    }
}

extension TraceWrite: Equatable where Value: Equatable {}
extension TraceWrite: Hashable where Value: Hashable {}
