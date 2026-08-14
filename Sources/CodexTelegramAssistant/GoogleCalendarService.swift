import Foundation
import Security

enum GoogleCalendarError: LocalizedError {
    case credentialsMissing
    case invalidCredentials
    case signingFailed(String)
    case invalidResponse
    case api(Int, String)

    var errorDescription: String? {
        switch self {
        case .credentialsMissing:
            return "Credencial do Google Calendar não encontrada."
        case .invalidCredentials:
            return "Credencial da service account inválida."
        case .signingFailed(let message):
            return "Não foi possível assinar a autenticação do Google: \(message)"
        case .invalidResponse:
            return "O Google Calendar retornou uma resposta inválida."
        case .api(let status, let message):
            return "Google Calendar (HTTP \(status)): \(message)"
        }
    }
}

struct VerifiedGoogleCalendar: Equatable {
    let id: String
    let displayName: String
    let accessRole: String
    let timeZone: String?

    var maximumAccess: CalendarAccess? {
        switch accessRole {
        case "owner", "writer": return .write
        case "reader": return .read
        default: return nil
        }
    }
}

struct GoogleCalendarEvent: Codable, Equatable {
    let id: String
    let summary: String
    let start: Date
    let end: Date
    let htmlLink: String?
}

actor GoogleCalendarService {
    private struct Credentials: Decodable {
        let clientEmail: String
        let privateKey: String
        let tokenURI: String

        enum CodingKeys: String, CodingKey {
            case clientEmail = "client_email"
            case privateKey = "private_key"
            case tokenURI = "token_uri"
        }
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let expiresIn: TimeInterval

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiresIn = "expires_in"
        }
    }

    private struct CalendarListEntry: Decodable {
        let id: String
        let summary: String
        let accessRole: String
        let timeZone: String?
    }

    private struct EventListResponse: Decodable {
        let items: [EventResource]
    }

    private struct EventResource: Codable {
        struct EventTime: Codable {
            let dateTime: String?
            let date: String?
            let timeZone: String?
        }

        let id: String?
        let summary: String?
        let start: EventTime
        let end: EventTime
        let htmlLink: String?
    }

    private struct EventWritePayload: Encodable {
        struct EventTime: Encodable {
            let dateTime: String
            let timeZone: String
        }

        let summary: String
        let start: EventTime
        let end: EventTime
    }

    private let credentialURL: URL
    private let session: URLSession
    private var cachedToken: (value: String, expiresAt: Date)?

    init(credentialURL: URL, session: URLSession = .shared) {
        self.credentialURL = credentialURL
        self.session = session
    }

    func serviceAccountEmail() throws -> String {
        try loadCredentials().clientEmail
    }

    func validateCredentials() async throws -> String {
        let credentials = try loadCredentials()
        _ = try await accessToken()
        return credentials.clientEmail
    }

    func verifyCalendar(calendarID: String) async throws -> VerifiedGoogleCalendar {
        let normalized = calendarID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { throw GoogleCalendarError.invalidCredentials }
        let path = "/calendar/v3/users/me/calendarList/\(pathComponent(normalized))"
        do {
            let data = try await request(path: path)
            return try verifiedCalendar(from: data)
        } catch GoogleCalendarError.api(let status, _) where status == 404 {
            let body = try JSONSerialization.data(withJSONObject: ["id": normalized])
            let data = try await request(
                path: "/calendar/v3/users/me/calendarList",
                method: "POST",
                body: body
            )
            return try verifiedCalendar(from: data)
        }
    }

    func listEvents(
        calendarID: String,
        from start: Date,
        to end: Date
    ) async throws -> [GoogleCalendarEvent] {
        let query = [
            URLQueryItem(name: "timeMin", value: Self.apiDate(start)),
            URLQueryItem(name: "timeMax", value: Self.apiDate(end)),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "100")
        ]
        let data = try await request(
            path: "/calendar/v3/calendars/\(pathComponent(calendarID))/events",
            query: query
        )
        let response = try JSONDecoder().decode(EventListResponse.self, from: data)
        return response.items.compactMap(Self.event(from:))
    }

    func createEvent(
        calendarID: String,
        title: String,
        start: Date,
        end: Date,
        timeZone: String
    ) async throws -> GoogleCalendarEvent {
        let payload = EventWritePayload(
            summary: title,
            start: .init(dateTime: Self.apiDate(start), timeZone: timeZone),
            end: .init(dateTime: Self.apiDate(end), timeZone: timeZone)
        )
        let body = try JSONEncoder().encode(payload)
        let data = try await request(
            path: "/calendar/v3/calendars/\(pathComponent(calendarID))/events",
            method: "POST",
            body: body
        )
        let resource = try JSONDecoder().decode(EventResource.self, from: data)
        guard let event = Self.event(from: resource) else {
            throw GoogleCalendarError.invalidResponse
        }
        return event
    }

    func deleteEvent(calendarID: String, eventID: String) async throws {
        _ = try await request(
            path: "/calendar/v3/calendars/\(pathComponent(calendarID))/events/\(pathComponent(eventID))",
            method: "DELETE"
        )
    }

    private func verifiedCalendar(from data: Data) throws -> VerifiedGoogleCalendar {
        let entry = try JSONDecoder().decode(CalendarListEntry.self, from: data)
        return VerifiedGoogleCalendar(
            id: entry.id,
            displayName: entry.summary,
            accessRole: entry.accessRole,
            timeZone: entry.timeZone
        )
    }

    private func request(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: Data? = nil,
        retryingAuthentication: Bool = true
    ) async throws -> Data {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.googleapis.com"
        components.percentEncodedPath = path
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw GoogleCalendarError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleCalendarError.invalidResponse
        }
        if http.statusCode == 401, retryingAuthentication {
            cachedToken = nil
            return try await self.request(
                path: path,
                method: method,
                query: query,
                body: body,
                retryingAuthentication: false
            )
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = Self.apiErrorMessage(data) ?? "erro sem detalhes"
            throw GoogleCalendarError.api(http.statusCode, message)
        }
        return data
    }

    private func accessToken() async throws -> String {
        if let cachedToken, cachedToken.expiresAt > Date().addingTimeInterval(60) {
            return cachedToken.value
        }
        let credentials = try loadCredentials()
        let now = Int(Date().timeIntervalSince1970)
        let header = ["alg": "RS256", "typ": "JWT"]
        let claims: [String: Any] = [
            "iss": credentials.clientEmail,
            "scope": "https://www.googleapis.com/auth/calendar",
            "aud": credentials.tokenURI,
            "iat": now,
            "exp": now + 3_600
        ]
        let encodedHeader = try Self.encodedJSON(header)
        let encodedClaims = try Self.encodedJSON(claims)
        let signingInput = "\(encodedHeader).\(encodedClaims)"
        let signature = try Self.sign(
            Data(signingInput.utf8),
            privateKeyPEM: credentials.privateKey
        )
        let assertion = "\(signingInput).\(Self.base64URL(signature))"
        var tokenRequest = URLRequest(url: URL(string: credentials.tokenURI)!)
        tokenRequest.httpMethod = "POST"
        tokenRequest.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        tokenRequest.httpBody = Self.formEncoded([
            "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
            "assertion": assertion
        ]).data(using: .utf8)
        let (data, response) = try await session.data(for: tokenRequest)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleCalendarError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw GoogleCalendarError.api(
                http.statusCode,
                Self.apiErrorMessage(data) ?? "falha na autenticação"
            )
        }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        cachedToken = (token.accessToken, Date().addingTimeInterval(token.expiresIn))
        return token.accessToken
    }

    private func loadCredentials() throws -> Credentials {
        guard FileManager.default.fileExists(atPath: credentialURL.path) else {
            throw GoogleCalendarError.credentialsMissing
        }
        do {
            return try JSONDecoder().decode(Credentials.self, from: Data(contentsOf: credentialURL))
        } catch {
            throw GoogleCalendarError.invalidCredentials
        }
    }

    private func pathComponent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathComponentAllowed) ?? value
    }

    private static func event(from resource: EventResource) -> GoogleCalendarEvent? {
        guard let id = resource.id,
              let start = parseEventDate(resource.start),
              let end = parseEventDate(resource.end) else { return nil }
        return GoogleCalendarEvent(
            id: id,
            summary: resource.summary ?? "(sem título)",
            start: start,
            end: end,
            htmlLink: resource.htmlLink
        )
    }

    private static func parseEventDate(_ value: EventResource.EventTime) -> Date? {
        if let dateTime = value.dateTime {
            return apiDateFormatter.date(from: dateTime) ?? plainAPIDateFormatter.date(from: dateTime)
        }
        if let date = value.date { return dayFormatter.date(from: date) }
        return nil
    }

    private static let apiDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let plainAPIDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func apiDate(_ date: Date) -> String {
        apiDateFormatter.string(from: date)
    }

    private static func encodedJSON(_ object: Any) throws -> String {
        base64URL(try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
    }

    private static func sign(_ data: Data, privateKeyPEM: String) throws -> Data {
        let base64 = privateKeyPEM
            .replacingOccurrences(of: "-----BEGIN PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----END PRIVATE KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let pkcs8Data = Data(base64Encoded: base64),
              let keyData = extractPKCS1PrivateKey(from: pkcs8Data) else {
            throw GoogleCalendarError.invalidCredentials
        }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        var keyError: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(keyData as CFData, attributes as CFDictionary, &keyError) else {
            let message = keyError?.takeRetainedValue().localizedDescription ?? "chave RSA inválida"
            throw GoogleCalendarError.signingFailed(message)
        }
        var signatureError: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            key,
            .rsaSignatureMessagePKCS1v15SHA256,
            data as CFData,
            &signatureError
        ) as Data? else {
            let message = signatureError?.takeRetainedValue().localizedDescription ?? "assinatura recusada"
            throw GoogleCalendarError.signingFailed(message)
        }
        return signature
    }

    private static func extractPKCS1PrivateKey(from pkcs8: Data) -> Data? {
        var outerIndex = 0
        guard let outer = readDERElement(pkcs8, index: &outerIndex), outer.tag == 0x30 else {
            return nil
        }
        let contents = Data(pkcs8[outer.contentRange])
        var index = 0
        guard let version = readDERElement(contents, index: &index), version.tag == 0x02,
              let algorithm = readDERElement(contents, index: &index), algorithm.tag == 0x30,
              let privateKey = readDERElement(contents, index: &index), privateKey.tag == 0x04 else {
            return nil
        }
        return Data(contents[privateKey.contentRange])
    }

    private static func readDERElement(
        _ data: Data,
        index: inout Int
    ) -> (tag: UInt8, contentRange: Range<Int>)? {
        guard index + 2 <= data.count else { return nil }
        let tag = data[index]
        index += 1
        let firstLength = data[index]
        index += 1
        let length: Int
        if firstLength & 0x80 == 0 {
            length = Int(firstLength)
        } else {
            let byteCount = Int(firstLength & 0x7f)
            guard byteCount > 0, byteCount <= 4, index + byteCount <= data.count else {
                return nil
            }
            var value = 0
            for _ in 0..<byteCount {
                value = (value << 8) | Int(data[index])
                index += 1
            }
            length = value
        }
        guard length >= 0, index + length <= data.count else { return nil }
        let range = index..<(index + length)
        index += length
        return (tag, range)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncoded(_ values: [String: String]) -> String {
        values.sorted(by: { $0.key < $1.key }).map { key, value in
            "\(formComponent(key))=\(formComponent(value))"
        }.joined(separator: "&")
    }

    private static func formComponent(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func apiErrorMessage(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8)
        }
        if let error = object["error"] as? [String: Any],
           let message = error["message"] as? String {
            return message
        }
        return object["error_description"] as? String
    }
}

private extension CharacterSet {
    static let urlPathComponentAllowed: CharacterSet = {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?%#")
        return allowed
    }()
}
