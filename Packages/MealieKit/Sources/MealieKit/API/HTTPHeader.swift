import Foundation

/// A header the server's reverse proxy asks for, like Cloudflare Access' `CF-Access-Client-Id`.
/// The app sends it with every request to the Mealie server, and nowhere else.
public struct HTTPHeader: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var value: String

    enum CodingKeys: String, CodingKey { case name, value }

    public init(name: String = "", value: String = "") {
        self.name = name
        self.value = value
    }

    /// Headers the app needs for itself; above all `Authorization`, which carries the API token.
    private static let reserved: Set<String> = ["authorization", "accept", "accept-language", "connection",
                                                "content-length", "content-type", "host"]

    /// Without the spaces and the colon that come along when copying "Name: value".
    var trimmed: HTTPHeader {
        HTTPHeader(name: name.trimmingCharacters(in: .whitespacesAndNewlines.union([":"])),
                   value: value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Whether name or value is still missing.
    public var isIncomplete: Bool { trimmed.name.isEmpty || trimmed.value.isEmpty }

    /// Whether the app can send it: a valid name it doesn't use itself, and a value of one line.
    public var isUsable: Bool {
        let header = trimmed
        return !isIncomplete && !Self.reserved.contains(header.name.lowercased())
            && header.name.wholeMatch(of: /[A-Za-z0-9!#$%&'*+.^_`|~\-]+/) != nil
            && !header.value.contains(where: \.isNewline)
    }
}

extension URLSession {
    /// Like `mealie`, but sends the given headers, too. Without any it is `mealie` itself.
    public static func mealie(headers: [HTTPHeader]) -> URLSession {
        let headers = headers.filter(\.isUsable).map(\.trimmed)
        guard !headers.isEmpty else { return .mealie }
        let configuration = URLSession.mealie.configuration
        for header in headers { configuration.httpAdditionalHeaders?[header.name] = header.value }
        return URLSession(configuration: configuration, delegate: SameHostRedirects(), delegateQueue: nil)
    }
}

/// Keeps the headers, which are usually secrets, from following a redirect to another server.
/// A proxy that doesn't accept them redirects to its login page, which the app can't use anyway.
final class SameHostRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        Self.allows(from: response.url, to: request.url) ? request : nil
    }

    /// The same host, and never from https down to http.
    static func allows(from old: URL?, to new: URL?) -> Bool {
        guard let old, let new, let host = old.host()?.lowercased(), host == new.host()?.lowercased() else { return false }
        return new.scheme?.lowercased() == "https" || old.scheme?.lowercased() == "http"
    }
}
