import Foundation

public struct InsightConflict: Codable, Identifiable, Equatable, Sendable {
    public var title: String
    public var detail: String
    public var memoNames: [String]?
    public var confidence: String?
    public var id: String { title + "|" + (memoNames ?? []).joined(separator: "|") }
}

public struct InsightReport: Codable, Equatable, Sendable {
    public var summary: String
    public var conflicts: [InsightConflict]?
    public var actions: [String]?
    public func validated(against names: Set<String>) throws -> InsightReport {
        for conflict in conflicts ?? [] {
            guard let evidence = conflict.memoNames, Set(evidence).count >= 2,
                  evidence.allSatisfy(names.contains) else { throw ClientError.invalidResponse }
        }
        return self
    }
    public var markdown: String {
        var parts = ["# AI 回顾", summary]
        for conflict in conflicts ?? [] {
            parts.append("## 待复核：" + conflict.title + "\n\n" + conflict.detail + "\n\n" + (conflict.memoNames ?? []).joined(separator: " · "))
        }
        if let actions, !actions.isEmpty { parts.append("## 可尝试的下一步\n\n" + actions.map { "- " + $0 }.joined(separator: "\n")) }
        parts.append("AI 生成，仅供回顾；潜在矛盾可能是时间、场景或观点变化，请结合原文判断。\n\n#墨流/AI回顾")
        return parts.joined(separator: "\n\n")
    }
}
