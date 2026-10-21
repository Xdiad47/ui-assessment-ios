import Foundation
import OSLog

private let logger = Logger(subsystem: "com.itzeazy.app", category: "API")

enum ItzeazyAPIError: LocalizedError {
    case invalidURL
    case httpError(Int, String?)
    case decodingError
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid request URL."
        case .httpError(_, let message):
            return message ?? "Something went wrong. Please try again."
        case .decodingError:
            return "Unexpected server response."
        case .networkError:
            return "Network unavailable. Please check your connection."
        }
    }
}

final class ItzeazyAPIService {
    static let shared = ItzeazyAPIService()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        session = URLSession(configuration: config)
    }

    func post<Req: Encodable, Res: Decodable>(
        endpoint: String,
        body: Req,
        token: String? = nil
    ) async throws -> Res {
        let urlString = AppEnvironment.current.baseURL + endpoint
        guard let url = URL(string: urlString) else {
            throw ItzeazyAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw ItzeazyAPIError.networkError(error)
        }

        // ── Request log ──────────────────────────────────────────
        logger.debug("➡️ POST \(urlString)")
        if let bodyData = request.httpBody,
           let bodyString = String(data: bodyData, encoding: .utf8) {
            logger.debug("   Body: \(bodyString)")
        }
        if token != nil {
            logger.debug("   Auth: Bearer token attached")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            logger.error("❌ Network error [\(endpoint)]: \(error.localizedDescription)")
            throw ItzeazyAPIError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ItzeazyAPIError.networkError(URLError(.badServerResponse))
        }

        // ── Response log ─────────────────────────────────────────
        let rawBody = String(data: data, encoding: .utf8) ?? "<non-UTF8 body>"
        if (200...299).contains(http.statusCode) {
            logger.debug("✅ \(http.statusCode) [\(endpoint)]")
            logger.debug("   Response: \(rawBody)")
        } else {
            logger.error("❌ \(http.statusCode) [\(endpoint)]")
            logger.error("   Response: \(rawBody)")
        }

        guard (200...299).contains(http.statusCode) else {
            try throwHTTPError(statusCode: http.statusCode, data: data, isAuthenticatedRequest: token != nil)
        }

        do {
            return try JSONDecoder().decode(Res.self, from: data)
        } catch let decodeError {
            logger.error("❌ Decode error [\(endpoint)]: \(decodeError)")
            throw ItzeazyAPIError.decodingError
        }
    }

    /// multipart/form-data POST — needed for endpoints that accept a file alongside plain fields
    /// (e.g. raising a ticket with an optional attachment). The typed `post<Req: Encodable>` above
    /// can't express this (Encodable only knows how to produce JSON), so this builds the multipart
    /// body by hand, following the same request/response logging and error-handling shape as every
    /// other method on this service.
    func postMultipart<Res: Decodable>(
        endpoint: String,
        fields: [String: String],
        fileField: String? = nil,
        fileData: Data? = nil,
        fileName: String? = nil,
        mimeType: String? = nil,
        token: String? = nil
    ) async throws -> Res {
        let urlString = AppEnvironment.current.baseURL + endpoint
        guard let url = URL(string: urlString) else {
            throw ItzeazyAPIError.invalidURL
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "accept")

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        var body = Data()
        for (key, value) in fields {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        if let fileField, let fileData, let fileName {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(mimeType ?? "application/octet-stream")\r\n\r\n".data(using: .utf8)!)
            body.append(fileData)
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        logger.debug("➡️ POST (multipart) \(urlString)")
        logger.debug("   Fields: \(fields.keys.joined(separator: ", "))\(fileField != nil ? " + file" : "")")
        if token != nil {
            logger.debug("   Auth: Bearer token attached")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            logger.error("❌ Network error [\(endpoint)]: \(error.localizedDescription)")
            throw ItzeazyAPIError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ItzeazyAPIError.networkError(URLError(.badServerResponse))
        }

        let rawBody = String(data: data, encoding: .utf8) ?? "<non-UTF8 body>"
        if (200...299).contains(http.statusCode) {
            logger.debug("✅ \(http.statusCode) [\(endpoint)]")
            logger.debug("   Response: \(rawBody)")
        } else {
            logger.error("❌ \(http.statusCode) [\(endpoint)]")
            logger.error("   Response: \(rawBody)")
        }

        guard (200...299).contains(http.statusCode) else {
            try throwHTTPError(statusCode: http.statusCode, data: data, isAuthenticatedRequest: token != nil)
        }

        do {
            return try JSONDecoder().decode(Res.self, from: data)
        } catch let decodeError {
            logger.error("❌ Decode error [\(endpoint)]: \(decodeError)")
            throw ItzeazyAPIError.decodingError
        }
    }

    func put<Req: Encodable, Res: Decodable>(
        endpoint: String,
        body: Req,
        token: String? = nil
    ) async throws -> Res {
        let urlString = AppEnvironment.current.baseURL + endpoint
        guard let url = URL(string: urlString) else {
            throw ItzeazyAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw ItzeazyAPIError.networkError(error)
        }

        logger.debug("➡️ PUT \(urlString)")
        if let bodyData = request.httpBody,
           let bodyString = String(data: bodyData, encoding: .utf8) {
            logger.debug("   Body: \(bodyString)")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            logger.error("❌ Network error [\(endpoint)]: \(error.localizedDescription)")
            throw ItzeazyAPIError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ItzeazyAPIError.networkError(URLError(.badServerResponse))
        }

        let rawBody = String(data: data, encoding: .utf8) ?? "<non-UTF8 body>"
        if (200...299).contains(http.statusCode) {
            logger.debug("✅ \(http.statusCode) [\(endpoint)]")
            logger.debug("   Response: \(rawBody)")
        } else {
            logger.error("❌ \(http.statusCode) [\(endpoint)]")
            logger.error("   Response: \(rawBody)")
        }

        guard (200...299).contains(http.statusCode) else {
            try throwHTTPError(statusCode: http.statusCode, data: data, isAuthenticatedRequest: token != nil)
        }

        do {
            return try JSONDecoder().decode(Res.self, from: data)
        } catch let decodeError {
            logger.error("❌ Decode error [\(endpoint)]: \(decodeError)")
            throw ItzeazyAPIError.decodingError
        }
    }

    func get<Res: Decodable>(
        endpoint: String,
        token: String? = nil
    ) async throws -> Res {
        let urlString = AppEnvironment.current.baseURL + endpoint
        guard let url = URL(string: urlString) else {
            throw ItzeazyAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "accept")

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        logger.debug("➡️ GET \(urlString)")
        if token != nil {
            logger.debug("   Auth: token attached")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            logger.error("❌ Network error [\(endpoint)]: \(error.localizedDescription)")
            throw ItzeazyAPIError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ItzeazyAPIError.networkError(URLError(.badServerResponse))
        }

        let rawBody = String(data: data, encoding: .utf8) ?? "<non-UTF8 body>"
        if (200...299).contains(http.statusCode) {
            logger.debug("✅ \(http.statusCode) [\(endpoint)]")
            logger.debug("   Response: \(rawBody)")
        } else {
            logger.error("❌ \(http.statusCode) [\(endpoint)]")
            logger.error("   Response: \(rawBody)")
        }

        guard (200...299).contains(http.statusCode) else {
            try throwHTTPError(statusCode: http.statusCode, data: data, isAuthenticatedRequest: token != nil)
        }

        do {
            return try JSONDecoder().decode(Res.self, from: data)
        } catch let decodeError {
            logger.error("❌ Decode error [\(endpoint)]: \(decodeError)")
            throw ItzeazyAPIError.decodingError
        }
    }

    func patch<Req: Encodable, Res: Decodable>(
        endpoint: String,
        body: Req,
        token: String? = nil
    ) async throws -> Res {
        let urlString = AppEnvironment.current.baseURL + endpoint
        guard let url = URL(string: urlString) else {
            throw ItzeazyAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "accept")

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw ItzeazyAPIError.networkError(error)
        }

        logger.debug("➡️ PATCH \(urlString)")
        if let bodyData = request.httpBody,
           let bodyString = String(data: bodyData, encoding: .utf8) {
            logger.debug("   Body: \(bodyString)")
        }
        if token != nil {
            logger.debug("   Auth: token attached")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            logger.error("❌ Network error [\(endpoint)]: \(error.localizedDescription)")
            throw ItzeazyAPIError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ItzeazyAPIError.networkError(URLError(.badServerResponse))
        }

        let rawBody = String(data: data, encoding: .utf8) ?? "<non-UTF8 body>"
        if (200...299).contains(http.statusCode) {
            logger.debug("✅ \(http.statusCode) [\(endpoint)]")
            logger.debug("   Response: \(rawBody)")
        } else {
            logger.error("❌ \(http.statusCode) [\(endpoint)]")
            logger.error("   Response: \(rawBody)")
        }

        guard (200...299).contains(http.statusCode) else {
            try throwHTTPError(statusCode: http.statusCode, data: data, isAuthenticatedRequest: token != nil)
        }

        do {
            return try JSONDecoder().decode(Res.self, from: data)
        } catch let decodeError {
            logger.error("❌ Decode error [\(endpoint)]: \(decodeError)")
            throw ItzeazyAPIError.decodingError
        }
    }

    func delete<Res: Decodable>(
        endpoint: String,
        token: String? = nil
    ) async throws -> Res {
        let urlString = AppEnvironment.current.baseURL + endpoint
        guard let url = URL(string: urlString) else {
            throw ItzeazyAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "accept")

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        logger.debug("➡️ DELETE \(urlString)")
        if token != nil {
            logger.debug("   Auth: Bearer token attached")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            logger.error("❌ Network error [\(endpoint)]: \(error.localizedDescription)")
            throw ItzeazyAPIError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ItzeazyAPIError.networkError(URLError(.badServerResponse))
        }

        let rawBody = String(data: data, encoding: .utf8) ?? "<non-UTF8 body>"
        if (200...299).contains(http.statusCode) {
            logger.debug("✅ \(http.statusCode) [\(endpoint)]")
            logger.debug("   Response: \(rawBody)")
        } else {
            logger.error("❌ \(http.statusCode) [\(endpoint)]")
            logger.error("   Response: \(rawBody)")
        }

        guard (200...299).contains(http.statusCode) else {
            try throwHTTPError(statusCode: http.statusCode, data: data, isAuthenticatedRequest: token != nil)
        }

        do {
            return try JSONDecoder().decode(Res.self, from: data)
        } catch let decodeError {
            logger.error("❌ Decode error [\(endpoint)]: \(decodeError)")
            throw ItzeazyAPIError.decodingError
        }
    }

    private func throwHTTPError(statusCode: Int, data: Data, isAuthenticatedRequest: Bool) throws -> Never {
        // Only a 401 on a request that carried a session token means the session
        // itself expired. A 401 on an unauthenticated call (e.g. login) just means
        // the submitted credentials were wrong and should not log the user out.
        if statusCode == 401 && isAuthenticatedRequest {
            NotificationCenter.default.post(name: .itzeazyUnauthorized, object: nil)
        }
        let serverMessage = try? JSONDecoder().decode(ServerErrorBody.self, from: data)
        throw ItzeazyAPIError.httpError(statusCode, serverMessage?.message)
    }

    private struct ServerErrorBody: Decodable {
        let message: String?
    }
}
