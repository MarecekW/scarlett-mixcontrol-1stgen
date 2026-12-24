/// Steps of a value to undo and redo.  Knows both ends of each step, so that
/// undoing can leave alone what the step didn't change.
struct UndoHistory<Value: Equatable> {
    struct Step: Equatable { let before, after: Value }

    private(set) var undoSteps: [Step] = []
    private(set) var redoSteps: [Step] = []
    /// The value when the change under way began.
    private(set) var start: Value?
    private var depth = 0
    private static var limit: Int { 100 }

    /// Everything until the matching `end` is one step.
    mutating func begin(_ value: Value) {
        if depth == 0 { start = value }
        depth += 1
    }

    mutating func end(_ value: Value, isUndoable: Bool = true) {
        guard depth > 0 else { return }
        depth -= 1
        guard depth == 0, let before = start else { return }
        start = nil
        guard isUndoable, before != value else { return }
        undoSteps.append(Step(before: before, after: value))
        if undoSteps.count > Self.limit { undoSteps.removeFirst() }
        redoSteps = []
    }

    /// Forget all steps.  One under way goes on from this value.
    mutating func clear(_ value: Value) {
        undoSteps = []
        redoSteps = []
        if depth > 0 { start = value }
    }

    /// Leave a change made by other means out of a step under way.
    mutating func amendStart(_ change: (inout Value) -> Void) {
        if start != nil { change(&start!) }
    }

    /// The step to take back.
    mutating func undo() -> Step? {
        guard depth == 0, let step = undoSteps.popLast() else { return nil }
        redoSteps.append(step)
        return step
    }

    /// The step to make again.
    mutating func redo() -> Step? {
        guard depth == 0, let step = redoSteps.popLast() else { return nil }
        undoSteps.append(step)
        return step
    }
}
