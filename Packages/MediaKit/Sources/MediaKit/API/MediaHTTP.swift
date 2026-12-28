import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import PatchNodeCore

/// Letters, digits and "-._~" only: Seerr refuses a query holding any reserved
/// character ("must be url encoded"), and a "+" would read as a space.
private let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

func strictlyEncoded(_ text: String) -> String {
    text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
}

/// `name=value` pairs, strictly encoded (query string or form body).
func encodedPairs(_ pairs: [(String, String)]) -> String {
    pairs.map { "\(strictlyEncoded($0.0))=\(strictlyEncoded($0.1))" }.joined(separator: "&")
}

/// Joins path segments onto a base URL, each one percent-encoded.
func endpoint(_ baseURL: URL, _ segments: [String], query: [(String, String)] = []) -> URL {
    var url = baseURL
    for segment in segments {
        url = url.appending(component: segment)
    }
    guard !query.isEmpty, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
    components.percentEncodedQuery = encodedPairs(query)
    return components.url ?? url
}

func jsonBody(_ object: [String: Any]) -> Data {
    (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

extension HTTPClientProtocol {
    /// Sends a request that changes a state: any 2xx is a success (201 created,
    /// 202 accepted, 204 no content). Never sent twice (`Method.allowsRetry`).
    @discardableResult
    func sendAction(_ spec: HTTPRequestSpec) async throws -> (status: Int, body: Data) {
        let (data, response) = try await fetchResponse(spec)
        guard (200..<300).contains(response.statusCode) else {
            throw ServiceProviderError.unexpectedStatus(response.statusCode)
        }
        return (response.statusCode, data)
    }
}

/// A secondary read: nil when it fails (missing right, older version) or takes
/// too long, so the service's main data still shows within the time a refresh
/// allows. Cancellation goes through.
func optional<T: Sendable>(timeout: Double = 6, _ work: @escaping @Sendable () async throws -> T) async throws -> T? {
    do {
        return try await withTimeout(seconds: timeout, work)
    } catch let error as CancellationError {
        throw error
    } catch {
        return nil
    }
}
