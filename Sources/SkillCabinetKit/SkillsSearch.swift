import Foundation

/// The skills.sh search API, the same one `skills find` calls.
public enum SkillsSearch {
    struct Response: Decodable { let skills: [SearchHit] }

    public static func search(_ query: String, owner: String? = nil, session: URLSession = .shared) async throws -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        var components = URLComponents(string: "https://skills.sh/api/search")!
        components.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        if let owner, !owner.isEmpty { components.queryItems?.append(URLQueryItem(name: "owner", value: owner)) }
        let (data, response) = try await session.data(from: components.url!)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw CLIError.badOutput("skills.sh search returned HTTP \(http.statusCode)")
        }
        return try decode(data)
    }

    public static func decode(_ data: Data) throws -> [SearchHit] {
        try JSONDecoder().decode(Response.self, from: data).skills
    }
}

/// Reads an installed skill's SKILL.md for its description and body.
public enum SkillFile {
    public static func summary(at folder: String) -> String? {
        guard let text = read(folder) else { return nil }
        return Frontmatter.parse(text)["description"]
    }

    public static func read(_ folder: String) -> String? {
        try? String(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent("SKILL.md"), encoding: .utf8)
    }
}
