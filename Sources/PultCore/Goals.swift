import Foundation

/// A task inside a goal: a line with a checkbox.
public struct GoalTask: Codable, Equatable, Identifiable {
    public var id: String
    public var goal: String
    public var title: String
    public var done: Bool
    public var createdAt: Date
    public var doneAt: Date?

    public init(id: String, goal: String, title: String, done: Bool = false, createdAt: Date, doneAt: Date? = nil) {
        self.id = id; self.goal = goal; self.title = title
        self.done = done; self.createdAt = createdAt; self.doneAt = doneAt
    }

    // Read leniently, like the rest of the marks.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        goal = try c.decodeIfPresent(String.self, forKey: .goal) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt)
    }
}

/// The outcome of editing a goal or a task.
public enum GoalEditResult: Equatable {
    case ok
    case empty       // empty name
    case duplicate   // this goal already exists
    case reserved    // "No goal" is reserved for the unsorted pile
    case missing     // no goal or task with this name
}

/// Everything needed to put a deleted goal back: its position, checkbox,
/// session links, folder rules and tasks. Other marks are left alone.
public struct GoalBackup: Equatable {
    public struct Rule: Equatable { public var index: Int; public var rule: FolderRule }
    public struct Task: Equatable { public var index: Int; public var task: GoalTask }
    public var name: String
    public var index: Int
    public var doneAt: Date?
    public var color: Int?
    public var goalOf: [String: String]
    public var rules: [Rule]
    public var tasks: [Task]
    public var focus: GoalFocus?     // whether this goal was in focus
}

public struct TaskBackup: Equatable {
    public var index: Int
    public var task: GoalTask
}

extension Overlay {
    /// A name without line breaks or extra spaces, at most `limit` characters.
    public static func cleanTitle(_ raw: String, limit: Int = 120) -> String {
        let parts = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        let joined = parts.joined(separator: " ")
        return joined.count > limit ? String(joined.prefix(limit)).trimmingCharacters(in: .whitespaces) : joined
    }

    private func sameName(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    private func nameCheck(_ name: String, except: String? = nil) -> GoalEditResult {
        if name.isEmpty { return .empty }
        if Overlay.reservedNames.contains(where: { sameName(name, $0) }) { return .reserved }
        if goals.contains(where: { $0 != except && sameName($0, name) }) { return .duplicate }
        return .ok
    }

    // MARK: goal color

    /// How many colors the goal palette has.
    public static let goalPalette = 8

    /// Color number of a goal. Until it has its own, use its position in the list.
    public func colorIndex(of name: String) -> Int {
        goalColor[name] ?? (goals.firstIndex(of: name) ?? 0) % Overlay.goalPalette
    }

    /// Gives every goal its own color: the first free one or, when none is free, the least used.
    /// After that, deleting or moving one goal does not recolor the others.
    public mutating func assignGoalColors() {
        for name in goals where goalColor[name] == nil {
            var used = [Int](repeating: 0, count: Overlay.goalPalette)
            for g in goals { if let c = goalColor[g], used.indices.contains(c) { used[c] += 1 } }
            goalColor[name] = used.indices.min { used[$0] < used[$1] } ?? 0
        }
    }

    // MARK: goals

    public var openGoals: [String] { goals.filter { goalsDone[$0] == nil } }
    public var doneGoals: [String] {
        goals.filter { goalsDone[$0] != nil }
            .sorted { (goalsDone[$0] ?? .distantPast) > (goalsDone[$1] ?? .distantPast) }
    }

    public func isGoalDone(_ name: String) -> Bool { goalsDone[name] != nil }

    @discardableResult
    public mutating func addGoal(_ raw: String) -> GoalEditResult {
        let name = Overlay.cleanTitle(raw, limit: 60)
        let check = nameCheck(name)
        guard check == .ok else { return check }
        goals.append(name)
        assignGoalColors()
        return .ok
    }

    /// Renames in one edit: the goal itself, session links, folder rules, tasks, checkbox.
    @discardableResult
    public mutating func renameGoal(_ old: String, to raw: String) -> GoalEditResult {
        guard let i = goals.firstIndex(of: old) else { return .missing }
        let name = Overlay.cleanTitle(raw, limit: 60)
        if name == old { return .ok }
        let check = nameCheck(name, except: old)
        guard check == .ok else { return check }
        goals[i] = name
        for (session, goal) in goalOf where goal == old { goalOf[session] = name }
        for j in folderRules.indices where folderRules[j].goal == old { folderRules[j].goal = name }
        for j in tasks.indices where tasks[j].goal == old { tasks[j].goal = name }
        if let at = goalsDone.removeValue(forKey: old) { goalsDone[name] = at }
        if let c = goalColor.removeValue(forKey: old) { goalColor[name] = c }
        if goalFocus?.goal == old { goalFocus?.goal = name }
        return .ok
    }

    /// Deletes a goal with everything that refers to it and returns a copy for Undo.
    @discardableResult
    public mutating func removeGoal(_ name: String) -> GoalBackup? {
        guard let i = goals.firstIndex(of: name) else { return nil }
        let backup = GoalBackup(
            name: name, index: i, doneAt: goalsDone[name], color: goalColor[name],
            goalOf: goalOf.filter { $0.value == name },
            rules: folderRules.enumerated().filter { $0.element.goal == name }
                .map { GoalBackup.Rule(index: $0.offset, rule: $0.element) },
            tasks: tasks.enumerated().filter { $0.element.goal == name }
                .map { GoalBackup.Task(index: $0.offset, task: $0.element) },
            focus: goalFocus?.goal == name ? goalFocus : nil
        )
        if goalFocus?.goal == name { goalFocus = nil }
        goals.remove(at: i)
        goalsDone[name] = nil
        goalColor[name] = nil
        goalOf = goalOf.filter { $0.value != name }
        folderRules.removeAll { $0.goal == name }
        tasks.removeAll { $0.goal == name }
        return backup
    }

    /// Restores a deleted goal. Does nothing if a goal with the same name has appeared since.
    @discardableResult
    public mutating func restoreGoal(_ b: GoalBackup) -> Bool {
        guard nameCheck(b.name) == .ok else { return false }
        goals.insert(b.name, at: min(b.index, goals.count))
        if let at = b.doneAt { goalsDone[b.name] = at }
        if let c = b.color { goalColor[b.name] = c }
        // A session that was moved to another goal in the meantime is not pulled back.
        for (session, goal) in b.goalOf where goalOf[session] == nil { goalOf[session] = goal }
        for r in b.rules { folderRules.insert(r.rule, at: min(r.index, folderRules.count)) }
        for t in b.tasks where !tasks.contains(where: { $0.id == t.task.id }) {
            tasks.insert(t.task, at: min(t.index, tasks.count))
        }
        if goalFocus == nil { goalFocus = b.focus }
        return true
    }

    /// The checkbox on the goal itself: done, or in progress again.
    public mutating func setGoalDone(_ name: String, _ done: Bool, now: Date) {
        guard goals.contains(name) else { return }
        goalsDone[name] = done ? now : nil
        if done, goalFocus?.goal == name { goalFocus = nil }
    }

    // MARK: goal focus

    /// Starts a focus. A done or missing goal cannot be held.
    @discardableResult
    public mutating func startFocus(on goal: String, minutes: Int, now: Date) -> Bool {
        guard goals.contains(goal), !isGoalDone(goal), minutes > 0 else { return false }
        goalFocus = GoalFocus(goal: goal, startedAt: now, until: now.addingTimeInterval(Double(minutes) * 60))
        return true
    }

    /// Switches the goal in the middle of a focus: the end time stays the same.
    @discardableResult
    public mutating func switchFocus(to goal: String, now: Date) -> Bool {
        guard let f = goalFocus, f.until > now, goals.contains(goal), !isGoalDone(goal) else { return false }
        goalFocus = GoalFocus(goal: goal, startedAt: now, until: f.until)
        return true
    }

    /// Moves a goal up or down among the open ones.
    public mutating func moveGoal(_ name: String, by delta: Int) {
        guard delta != 0, let from = goals.firstIndex(of: name) else { return }
        var i = from
        var left = abs(delta)
        while left > 0 {
            var j = i + (delta > 0 ? 1 : -1)
            // Done goals are not visible in the list: step over them.
            while goals.indices.contains(j), goalsDone[goals[j]] != nil { j += delta > 0 ? 1 : -1 }
            guard goals.indices.contains(j) else { break }
            goals.swapAt(i, j)
            i = j
            left -= 1
        }
    }

    // MARK: tasks

    /// Tasks of a goal: open ones first in the order they were added, then done ones, newest on top.
    public func tasks(of goal: String) -> [GoalTask] {
        let mine = tasks.filter { $0.goal == goal }
        let open = mine.filter { !$0.done }
        let done = mine.filter(\.done).sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
        return open + done
    }

    public func taskProgress(of goal: String) -> (done: Int, total: Int) {
        let mine = tasks.filter { $0.goal == goal }
        return (mine.filter(\.done).count, mine.count)
    }

    @discardableResult
    public mutating func addTask(goal: String, title raw: String, now: Date, id: String = UUID().uuidString) -> GoalEditResult {
        guard goals.contains(goal) else { return .missing }
        let title = Overlay.cleanTitle(raw)
        guard !title.isEmpty else { return .empty }
        tasks.append(GoalTask(id: id, goal: goal, title: title, createdAt: now))
        return .ok
    }

    @discardableResult
    public mutating func renameTask(_ id: String, to raw: String) -> GoalEditResult {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return .missing }
        let title = Overlay.cleanTitle(raw)
        guard !title.isEmpty else { return .empty }
        tasks[i].title = title
        return .ok
    }

    public mutating func toggleTask(_ id: String, now: Date) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].done.toggle()
        tasks[i].doneAt = tasks[i].done ? now : nil
    }

    @discardableResult
    public mutating func removeTask(_ id: String) -> TaskBackup? {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return nil }
        return TaskBackup(index: i, task: tasks.remove(at: i))
    }

    @discardableResult
    public mutating func restoreTask(_ b: TaskBackup) -> Bool {
        guard goals.contains(b.task.goal), !tasks.contains(where: { $0.id == b.task.id }) else { return false }
        tasks.insert(b.task, at: min(b.index, tasks.count))
        return true
    }
}
