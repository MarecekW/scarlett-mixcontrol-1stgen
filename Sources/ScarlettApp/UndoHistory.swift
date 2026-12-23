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

    mutating func end(_ value: Value) {
        guard depth > 0 else { return }   // cleared meanwhile
        depth -= 1
        guard depth == 0, let before = start else { return }
        start = nil
        guard before != value else { return }
        undoSteps.append(Step(before: before, after: value))
        if undoSteps.count > Self.limit { undoSteps.removeFirst() }
        redoSteps = []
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
