import Foundation

/// Reads Hacker News stories through the Algolia Hacker News Search API
/// (https://hn.algolia.com/api). No authentication; one request per refresh.
///
/// Selection follows the "top 10" filter of hckrnews.com: the 10 stories with
/// the most points. hckrnews.com applies the filter per UTC day and lists the
/// stories newest first; Overview uses the past 24 hours and lists them by points.
enum HackerNewsReader {
    struct Story: Identifiable, Equatable {
        let id: String
        let title: String
        let points: Int
        let comments: Int
        let created: Date
        /// Article URL; nil for text posts (Ask HN and similar).
        let url: URL?

        var discussionURL: URL { URL(string: "https://news.ycombinator.com/item?id=\(id)")! }
        /// Host of the article without "www.", e.g. "neil.fraser.name".
        var source: String? { url?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } }
    }

    /// The `limit` stories with the most points from the past 24 hours, most points first.
    static func topStories(limit: Int, now: Date = Date()) async throws -> [Story] {
        let since = Int(now.timeIntervalSince1970) - 24 * 60 * 60
        var components = URLComponents(string: "https://hn.algolia.com/api/v1/search_by_date")!
        components.queryItems = [
            URLQueryItem(name: "tags", value: "story"),
            // The points floor keeps the response small; the top 10 are far above it.
            URLQueryItem(name: "numericFilters", value: "created_at_i>\(since),points>=20"),
            URLQueryItem(name: "hitsPerPage", value: "1000"),
            URLQueryItem(name: "attributesToRetrieve", value: "title,url,points,num_comments,created_at_i"),
            URLQueryItem(name: "attributesToHighlight", value: ""),
        ]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        let hits = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["hits"] as? [[String: Any]] ?? []
        let stories = hits.compactMap { hit -> Story? in
            guard let id = hit["objectID"] as? String, let title = hit["title"] as? String,
                  let created = hit["created_at_i"] as? Int else { return nil }
            return Story(id: id, title: title,
                         points: hit["points"] as? Int ?? 0,
                         comments: hit["num_comments"] as? Int ?? 0,
                         created: Date(timeIntervalSince1970: TimeInterval(created)),
                         url: (hit["url"] as? String).flatMap(URL.init(string:)))
        }
        return Array(stories.sorted { $0.points > $1.points }.prefix(limit))
    }
}
