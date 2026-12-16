import Foundation

/// Reads open GitHub pull requests through the `gh` CLI (`gh api graphql`),
/// using the account `gh` is signed in to. One request per refresh.
enum GitHubReader {
    struct PullRequest: Identifiable, Equatable {
        enum Status: Equatable {
            case draft, checksFailing, changesRequested, conflict, reviewRequired, approved
        }

        let url: URL
        let repository: String   // "owner/name"
        let number: Int
        let title: String
        let updated: Date
        /// Most urgent status, in the order of `Status`; nil when none applies.
        let status: Status?

        var id: URL { url }
        /// Repository name without the owner, then the number, e.g. "portal#123".
        var reference: String { "\(repository.split(separator: "/").last ?? "")#\(number)" }
    }

    struct Result: Equatable {
        var reviewRequested: [PullRequest] = []
        var authored: [PullRequest] = []
        /// Assigned to the user, excluding pull requests already in the other two lists.
        var assigned: [PullRequest] = []
    }

    struct GitHubError: Error, CustomStringConvertible {
        let description: String
    }

    private static let query = """
    query($review: String!, $mine: String!, $assigned: String!) {
      review: search(query: $review, type: ISSUE, first: 20) { nodes { ...pr } }
      mine: search(query: $mine, type: ISSUE, first: 20) { nodes { ...pr } }
      assigned: search(query: $assigned, type: ISSUE, first: 20) { nodes { ...pr } }
    }
    fragment pr on PullRequest {
      number title url isDraft updatedAt mergeable reviewDecision
      repository { nameWithOwner }
      commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
    }
    """

    /// Apps opened from Finder do not get the shell's PATH, so `gh` is looked up here.
    private static let ghPaths = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"]

    static func fetch() async throws -> Result {
        guard let gh = ghPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw GitHubError(description: "gh not found in /opt/homebrew/bin or /usr/local/bin")
        }
        let base = "is:open is:pr archived:false sort:updated-desc"
        let data = try await run(gh, ["api", "graphql",
                                      "-f", "query=\(query)",
                                      "-f", "review=\(base) review-requested:@me",
                                      "-f", "mine=\(base) author:@me",
                                      "-f", "assigned=\(base) assignee:@me"])
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["data"] as? [String: Any] else {
            let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["errors"]
            throw GitHubError(description: "GraphQL: \(message.map { "\($0)" } ?? "invalid response")")
        }
        func list(_ key: String) -> [PullRequest] {
            let nodes = (results[key] as? [String: Any])?["nodes"] as? [[String: Any]] ?? []
            return nodes.compactMap(parse)
        }
        var result = Result(reviewRequested: list("review"), authored: list("mine"))
        let shown = Set((result.reviewRequested + result.authored).map(\.url))
        result.assigned = list("assigned").filter { !shown.contains($0.url) }
        return result
    }

    private static func parse(_ node: [String: Any]) -> PullRequest? {
        guard let urlString = node["url"] as? String, let url = URL(string: urlString),
              let number = node["number"] as? Int, let title = node["title"] as? String,
              let repository = (node["repository"] as? [String: Any])?["nameWithOwner"] as? String else { return nil }
        let commit = ((node["commits"] as? [String: Any])?["nodes"] as? [[String: Any]])?.first?["commit"] as? [String: Any]
        let checks = (commit?["statusCheckRollup"] as? [String: Any])?["state"] as? String

        let status: PullRequest.Status?
        if node["isDraft"] as? Bool == true { status = .draft }
        else if checks == "FAILURE" || checks == "ERROR" { status = .checksFailing }
        else if node["reviewDecision"] as? String == "CHANGES_REQUESTED" { status = .changesRequested }
        else if node["mergeable"] as? String == "CONFLICTING" { status = .conflict }
        else if node["reviewDecision"] as? String == "REVIEW_REQUIRED" { status = .reviewRequired }
        else if node["reviewDecision"] as? String == "APPROVED" { status = .approved }
        else { status = nil }

        let updated = (node["updatedAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } ?? .distantPast
        return PullRequest(url: url, repository: repository, number: number, title: title,
                           updated: updated, status: status)
    }

    private static func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let output = Pipe(), errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let errorText = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw GitHubError(description: "gh exited \(process.terminationStatus): "
                                  + errorText.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return data
        }.value
    }
}
