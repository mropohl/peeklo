import Foundation

enum GoogleHandoff {
    static func calendar(title: String, location: String, start: Date, end: Date) -> URL? {
        guard end > start else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let dates = [start, end].map { formatter.string(from: $0).replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "") }.joined(separator: "/")
        return url(host: "calendar.google.com", path: "/calendar/render", items: [
            .init(name: "action", value: "TEMPLATE"), .init(name: "text", value: title),
            .init(name: "dates", value: dates), .init(name: "location", value: location)
        ])
    }

    private static func url(host: String, path: String, items: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url, url.absoluteString.utf8.count <= 8_000 else { return nil }
        return url
    }
}
