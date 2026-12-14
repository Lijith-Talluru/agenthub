import Foundation

enum SupabaseClientError: LocalizedError {
    case notConfigured
    case unauthenticated
    case invalidResponse
    case serverError(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Supabase URL and publishable key are not configured in Settings."
        case .unauthenticated:
            return "Please sign in to your AgentHub account in Settings."
        case .invalidResponse:
            return "Received an unexpected response from Supabase."
        case .serverError(let code, let message):
            return "Supabase error (\(code)): \(message)"
        }
    }
}

/// Lightweight URLSession client for Supabase Auth, PostgREST, and Edge Functions.
@MainActor
final class SupabaseHTTPClient {
    private let urlSession: URLSession
    private let sessionStore: KeychainSessionStore
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    var projectURLString: String
    var publishableKey: String
    private(set) var currentSession: SupabaseSession?

    init(
        projectURLString: String = "",
        publishableKey: String = "",
        sessionStore: KeychainSessionStore = KeychainSessionStore(),
        urlSession: URLSession = .shared
    ) {
        self.projectURLString = projectURLString
        self.publishableKey = publishableKey
        self.sessionStore = sessionStore
        self.urlSession = urlSession
        self.currentSession = sessionStore.load()

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
    }

    var isConfigured: Bool {
        guard let url = baseURL, url.scheme?.lowercased() == "https", url.host != nil else {
            return false
        }
        return !publishableKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var baseURL: URL? {
        URL(string: projectURLString.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Auth

    func signIn(email: String, password: String) async throws -> SupabaseSession {
        guard let base = baseURL, isConfigured else { throw SupabaseClientError.notConfigured }
        let endpoint = base.appending(path: "auth/v1/token")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "grant_type", value: "password")]

        let payload = ["email": email, "password": password]
        let data = try await sendRawRequest(
            url: components.url!,
            method: "POST",
            body: try encoder.encode(payload),
            bearerToken: nil
        )
        let session = try parseAuthSession(from: data)
        currentSession = session
        sessionStore.save(session)
        return session
    }

    func signUp(email: String, password: String) async throws -> SupabaseSession {
        guard let base = baseURL, isConfigured else { throw SupabaseClientError.notConfigured }
        let endpoint = base.appending(path: "auth/v1/signup")
        let payload = ["email": email, "password": password]
        let data = try await sendRawRequest(
            url: endpoint,
            method: "POST",
            body: try encoder.encode(payload),
            bearerToken: nil
        )
        let session = try parseAuthSession(from: data)
        currentSession = session
        sessionStore.save(session)
        return session
    }

    func signOut() async {
        if let base = baseURL, isConfigured, let token = currentSession?.accessToken {
            let endpoint = base.appending(path: "auth/v1/logout")
            _ = try? await sendRawRequest(url: endpoint, method: "POST", body: nil, bearerToken: token)
        }
        currentSession = nil
        sessionStore.clear()
    }

    func validAccessToken() async throws -> String {
        guard let session = currentSession else {
            throw SupabaseClientError.unauthenticated
        }
        if !session.isExpired {
            return session.accessToken
        }
        guard let base = baseURL, isConfigured else {
            throw SupabaseClientError.notConfigured
        }
        let endpoint = base.appending(path: "auth/v1/token")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]
        let data = try await sendRawRequest(
            url: components.url!,
            method: "POST",
            body: try encoder.encode(["refresh_token": session.refreshToken]),
            bearerToken: nil
        )
        let refreshed = try parseAuthSession(from: data)
        currentSession = refreshed
        sessionStore.save(refreshed)
        return refreshed.accessToken
    }

    // MARK: - PostgREST & Edge Functions

    func restGet<T: Decodable>(_ path: String, queryItems: [URLQueryItem] = []) async throws -> T {
        guard let base = baseURL, isConfigured else { throw SupabaseClientError.notConfigured }
        let token = try await validAccessToken()
        var components = URLComponents(url: base.appending(path: "rest/v1/\(path)"), resolvingAgainstBaseURL: false)!
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        let data = try await sendRawRequest(url: components.url!, method: "GET", body: nil, bearerToken: token)
        return try decoder.decode(T.self, from: data)
    }

    func restPost<Body: Encodable, T: Decodable>(_ path: String, body: Body, preferRepresentation: Bool = true) async throws -> T {
        guard let base = baseURL, isConfigured else { throw SupabaseClientError.notConfigured }
        let token = try await validAccessToken()
        let url = base.appending(path: "rest/v1/\(path)")
        var extraHeaders: [String: String] = [:]
        if preferRepresentation {
            extraHeaders["Prefer"] = "return=representation"
        }
        let data = try await sendRawRequest(
            url: url,
            method: "POST",
            body: try encoder.encode(body),
            bearerToken: token,
            extraHeaders: extraHeaders
        )
        return try decoder.decode(T.self, from: data)
    }

    func restUpsert<Body: Encodable, T: Decodable>(_ path: String, onConflict: String, body: Body) async throws -> T {
        guard let base = baseURL, isConfigured else { throw SupabaseClientError.notConfigured }
        let token = try await validAccessToken()
        var components = URLComponents(url: base.appending(path: "rest/v1/\(path)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "on_conflict", value: onConflict)]
        let data = try await sendRawRequest(
            url: components.url!,
            method: "POST",
            body: try encoder.encode(body),
            bearerToken: token,
            extraHeaders: ["Prefer": "resolution=merge-duplicates,return=representation"]
        )
        return try decoder.decode(T.self, from: data)
    }

    func restPatch<Body: Encodable, T: Decodable>(_ path: String, queryItems: [URLQueryItem], body: Body) async throws -> T {
        guard let base = baseURL, isConfigured else { throw SupabaseClientError.notConfigured }
        let token = try await validAccessToken()
        var components = URLComponents(url: base.appending(path: "rest/v1/\(path)"), resolvingAgainstBaseURL: false)!
        components.queryItems = queryItems
        let data = try await sendRawRequest(
            url: components.url!,
            method: "PATCH",
            body: try encoder.encode(body),
            bearerToken: token,
            extraHeaders: ["Prefer": "return=representation"]
        )
        return try decoder.decode(T.self, from: data)
    }

    func invokeFunction<Body: Encodable, T: Decodable>(_ name: String, body: Body) async throws -> T {
        guard let base = baseURL, isConfigured else { throw SupabaseClientError.notConfigured }
        let token = try await validAccessToken()
        let url = base.appending(path: "functions/v1/\(name)")
        let data = try await sendRawRequest(
            url: url,
            method: "POST",
            body: try encoder.encode(body),
            bearerToken: token
        )
        return try decoder.decode(T.self, from: data)
    }

    // MARK: - Helpers

    private func sendRawRequest(
        url: URL,
        method: String,
        body: Data?,
        bearerToken: String?,
        extraHeaders: [String: String] = [:]
    ) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearerToken {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await urlSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SupabaseClientError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = Self.extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw SupabaseClientError.serverError(statusCode: httpResponse.statusCode, message: message)
        }
        return data
    }

    private func parseAuthSession(from data: Data) throws -> SupabaseSession {
        struct AuthResponse: Decodable {
            struct User: Decodable {
                let id: UUID
                let email: String?
            }
            let access_token: String
            let refresh_token: String
            let expires_in: Double?
            let user: User
        }

        let decoded = try decoder.decode(AuthResponse.self, from: data)
        return SupabaseSession(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token,
            userID: decoded.user.id,
            email: decoded.user.email,
            expiresAt: Date().addingTimeInterval(decoded.expires_in ?? 3600)
        )
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8)
        }
        return (dict["error_description"] as? String)
            ?? (dict["message"] as? String)
            ?? (dict["error"] as? String)
            ?? (dict["msg"] as? String)
    }
}
