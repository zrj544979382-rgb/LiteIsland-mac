import Foundation

struct Idea: Codable, Equatable, Identifiable {
    let id: UUID
    let body: String
    let created: Date
    var tags: [String]
    static func classify(_ text: String) -> [String] {
        let rules = [("课程",["课程","课件","教学","讲师"]),("产品",["产品","需求","用户","设计"]),
                     ("技术",["开发","代码","模型","Agent"]),("学习",["学习","读书","一堂"])]
        let found = rules.filter { rule in rule.1.contains { text.localizedCaseInsensitiveContains($0) } }.map { $0.0 }
        return found.isEmpty ? ["随想"] : found
    }
}

struct Island: Codable, Equatable {
    var ideaSync:IdeaQueue?
    var daily: DailyBook?
    var draft = ""
    var ideas = [Idea]()
    var tagsProvider: ReviewConfig?
    var aiTags: Bool { tagsProvider != nil }

    mutating func capture(_ date: Date) throws -> Idea {
        guard !draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            throw WorkspaceError.invalid("请先写下灵感")
        }
        let idea = Idea(id:UUID(),body:draft,created:date,tags:Idea.classify(draft))
        ideas.insert(idea,at:0)
        // Persist the job with the original. Allow AI to finish before the first upload.
        let delay:TimeInterval=aiTags ? 105:2
        ideaSync?.pending.append(.init(id:idea.id,next:date.addingTimeInterval(delay)))
        draft = ""
        return idea
    }
    func reunion(_ now: Date,_ zone: TimeZone) -> Idea? {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = zone
        let start = calendar.startOfDay(for:now)
        let older = ideas.filter { $0.created < start }
        guard !older.isEmpty else { return nil }
        let day = calendar.ordinality(of:.day,in:.era,for:start) ?? 0
        return older[day % older.count]
    }
}
