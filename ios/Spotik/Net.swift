import Foundation
import Security

/// Trusts only our own Caddy root CA (bundled as ca.der), so the app works with a
/// private certificate on a bare IP and is not exposed to public-CA MITM.
final class PinnedSessionDelegate: NSObject, URLSessionDelegate {
    private let anchor: SecCertificate? = {
        guard let url = Bundle.main.url(forResource: "ca", withExtension: "der"),
              let data = try? Data(contentsOf: url) else { return nil }
        return SecCertificateCreateWithData(nil, data as CFData)
    }()

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust, let anchor else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        // Chain must lead to our CA. Hostname is not checked: the CA only ever signs this server.
        SecTrustSetAnchorCertificates(trust, [anchor] as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)
        SecTrustSetPolicies(trust, SecPolicyCreateBasicX509())
        if SecTrustEvaluateWithError(trust, nil) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}

struct APIError: LocalizedError {
    let status: Int
    var errorDescription: String? { status == 401 ? "Неверный токен" : "Ошибка сервера (\(status))" }
}

final class API {
    let session = URLSession(configuration: .ephemeral, delegate: PinnedSessionDelegate(), delegateQueue: nil)
    var base: URL
    var token: String

    init(base: URL, token: String) { self.base = base; self.token = token }

    private func url(_ path: String, _ query: [String: String] = [:]) -> URL {
        var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return c.url!
    }

    @discardableResult
    func call(_ path: String, query: [String: String] = [:], body: [String: Any]? = nil) async throws -> Data {
        var r = URLRequest(url: url(path, query))
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.timeoutInterval = 20
        if let body {
            r.httpMethod = "POST"
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: r) } catch {
            let e = error as NSError
            if e.code != NSURLErrorCancelled { NSLog("SPOTIK net error %@ %d %@ underlying=%@", e.domain, e.code, e.localizedDescription, String(describing: e.userInfo[NSUnderlyingErrorKey])) }
            throw error
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError(status: code) }
        return data
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await call(path, query: query))
    }

    func wsURL(_ path: String) -> URL {
        var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        c.scheme = "wss"
        c.queryItems = [URLQueryItem(name: "token", value: token)]
        return c.url!
    }
}
