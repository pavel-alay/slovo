import Foundation

/// Requests and answers of DeepL's `/v2/translate`.
public enum DeepL {
    public struct Translation: Equatable, Sendable {
        public var text: String
        public var detected: Language?

        public init(text: String, detected: Language?) {
            self.text = text
            self.detected = detected
        }
    }

    public struct Failure: Error, Equatable, Sendable, CustomStringConvertible {
        public var description: String
        public init(_ description: String) { self.description = description }
    }

    /// Keys of the free plan end in `:fx` and have their own host.
    public static func host(forKey key: String) -> String {
        key.hasSuffix(":fx") ? "api-free.deepl.com" : "api.deepl.com"
    }

    public static func request(text: String, target: Language, source: Language?, key: String) -> URLRequest {
        request(texts: [text], target: target, source: source, key: key)
    }

    /// Several texts in one request (DeepL takes up to 50); the answer keeps their order. `context` steers
    /// the meaning without being translated or billed.
    public static func request(texts: [String], target: Language, source: Language?, key: String,
                               context: String? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://\(host(forKey: key))/v2/translate")!)
        request.httpMethod = "POST"
        request.setValue("DeepL-Auth-Key \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var fields = texts.map { ("text", $0) } + [("target_lang", target.deepLTarget)]
        if let source { fields.append(("source_lang", source.rawValue)) }
        if let context { fields.append(("context", context)) }
        request.httpBody = Data(fields.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&").utf8)
        request.timeoutInterval = 15
        return request
    }

    public static func decode(_ data: Data) throws -> Translation {
        guard let first = try decodeAll(data).first else { throw Failure("DeepL: unexpected answer") }
        return first
    }

    public static func decodeAll(_ data: Data) throws -> [Translation] {
        struct Body: Decodable {
            struct Item: Decodable {
                var text: String
                var detected_source_language: String?
            }
            var translations: [Item]
        }
        guard let items = (try? JSONDecoder().decode(Body.self, from: data))?.translations, !items.isEmpty else {
            throw Failure("DeepL: unexpected answer")
        }
        return items.map { Translation(text: $0.text, detected: $0.detected_source_language.flatMap(Language.init(deepL:))) }
    }

    /// A short message for a status outside 200–299.
    /// `server`: the Server header. An answer that is not DeepL's (a proxy's HTML page) says so.
    public static func failure(status: Int, body: Data, server: String? = nil) -> Failure {
        let html = body.prefix(64).contains(UInt8(ascii: "<"))
        if html || (server.map { !$0.isEmpty && !$0.lowercased().contains("deepl") } ?? false) {
            return Failure("Blocked by a proxy (\(status)), not DeepL: set \"proxy\": \"none\" in config.json")
        }
        switch status {
        case 403: return Failure("DeepL: the key was refused (403)")
        case 429: return Failure("DeepL: too many requests (429)")
        case 456: return Failure("DeepL: quota used up (456)")
        default:
            struct Message: Decodable { var message: String }
            let message = (try? JSONDecoder().decode(Message.self, from: body))?.message
            return Failure("DeepL: \(message ?? "HTTP \(status)")")
        }
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
