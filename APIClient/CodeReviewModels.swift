import Foundation

enum ReviewSeverity: String, Codable, CaseIterable, Identifiable {
    case high
    case medium
    case low

    var id: String { rawValue }

    var title: String {
        rawValue.uppercased()
    }
}

struct ReviewFinding: Codable, Identifiable, Hashable {
    let id: String
    let severity: ReviewSeverity
    let file: String?
    let title: String
    let explanation: String
    let recommendation: String

    init(
        id: String = UUID().uuidString,
        severity: ReviewSeverity,
        file: String? = nil,
        title: String,
        explanation: String,
        recommendation: String
    ) {
        self.id = id
        self.severity = severity
        self.file = file
        self.title = title
        self.explanation = explanation
        self.recommendation = recommendation
    }
}

struct CodeReviewResult: Codable, Hashable {
    var summary: String
    var bugs: [ReviewFinding]
    var architectureIssues: [ReviewFinding]
    var recommendations: [ReviewFinding]
    var branch: String?
    var changedFiles: [String]
    var generatedAt: Date

    init(
        summary: String,
        bugs: [ReviewFinding] = [],
        architectureIssues: [ReviewFinding] = [],
        recommendations: [ReviewFinding] = [],
        branch: String? = nil,
        changedFiles: [String] = [],
        generatedAt: Date = Date()
    ) {
        self.summary = summary
        self.bugs = bugs
        self.architectureIssues = architectureIssues
        self.recommendations = recommendations
        self.branch = branch
        self.changedFiles = changedFiles
        self.generatedAt = generatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case summary
        case bugs
        case architectureIssues
        case recommendations
        case branch
        case changedFiles
        case generatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        bugs = try container.decodeIfPresent([ReviewFinding].self, forKey: .bugs) ?? []
        architectureIssues = try container.decodeIfPresent([ReviewFinding].self, forKey: .architectureIssues) ?? []
        recommendations = try container.decodeIfPresent([ReviewFinding].self, forKey: .recommendations) ?? []
        branch = try container.decodeIfPresent(String.self, forKey: .branch)
        changedFiles = try container.decodeIfPresent([String].self, forKey: .changedFiles) ?? []
        generatedAt = try container.decodeIfPresent(Date.self, forKey: .generatedAt) ?? Date()
    }

    var totalFindingsCount: Int {
        bugs.count + architectureIssues.count + recommendations.count
    }

    var chatFormattedText: String {
        markdownText
    }

    var markdownText: String {
        var lines: [String] = [
            "# Code Review",
            "",
            "## Summary",
            summary.trimmingCharacters(in: .whitespacesAndNewlines)
        ]

        if let branch, !branch.isEmpty {
            lines.append("")
            lines.append("- Branch: `\(branch)`")
        }

        if !changedFiles.isEmpty {
            lines.append("- Changed files: \(changedFiles.count)")
            lines.append("")
            lines.append("## Changed Files")
            lines.append(contentsOf: changedFiles.map { "- `\($0)`" })
        }

        appendSection("Potential Bugs", findings: bugs, to: &lines)
        appendSection("Architectural Issues", findings: architectureIssues, to: &lines)
        appendSection("Recommendations", findings: recommendations, to: &lines)

        lines.append("")
        lines.append("_Generated at \(Self.timestampFormatter.string(from: generatedAt))_")
        return lines.joined(separator: "\n")
    }

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private func appendSection(_ title: String, findings: [ReviewFinding], to lines: inout [String]) {
        lines.append("")
        lines.append("## \(title)")

        guard !findings.isEmpty else {
            lines.append("No issues found.")
            return
        }

        for finding in findings {
            lines.append("- [\(finding.severity.title)] \(finding.title)")
            if let file = finding.file?.trimmingCharacters(in: .whitespacesAndNewlines), !file.isEmpty {
                lines.append("  File: `\(file)`")
            }
            lines.append("  Why: \(finding.explanation)")
            lines.append("  Recommendation: \(finding.recommendation)")
        }
    }
}

enum CodeReviewExportError: LocalizedError {
    case failedToEncode

    var errorDescription: String? {
        switch self {
        case .failedToEncode:
            return "Failed to export code review."
        }
    }
}

enum CodeReviewExporter {
    static func exportMarkdownFile(for result: CodeReviewResult) throws -> URL {
        let base = sanitizedFilenameComponent(result.branch ?? "review")
        let filename = "code-review-\(base)-\(UUID().uuidString.prefix(8)).md"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        guard let data = result.markdownText.data(using: .utf8) else {
            throw CodeReviewExportError.failedToEncode
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func sanitizedFilenameComponent(_ value: String) -> String {
        let sanitized = value
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: " ", with: "-")
            .lowercased()
        return sanitized.isEmpty ? "review" : sanitized
    }
}
