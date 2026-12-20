import Foundation

/// The generated client's HTTP layer with the account added: every request carries
/// the bearer token while signed in; a 401 refreshes the token once and retries;
/// a 429 waits as long as the server asks and retries once. The iOS equivalent of
/// Android's `BearerInterceptor` + `TokenAuthenticator` + `ApiHeadersInterceptor`.
final class BearerRequestBuilderFactory: RequestBuilderFactory {
    func getNonDecodableBuilder<T>() -> RequestBuilder<T>.Type { BearerRequestBuilder<T>.self }
    func getBuilder<T: Decodable>() -> RequestBuilder<T>.Type { BearerDecodableRequestBuilder<T>.self }
}

private typealias Completion<T> = (_ result: Swift.Result<Response<T>, ErrorResponse>) -> Void

private enum BearerRetry {
    /// Runs `attempt` with the current token, retrying once after a refresh (401) or a pause (429).
    static func run<T>(urlString: String,
                       setAuth: @escaping (String?) -> Void,
                       attempt: @escaping (@escaping Completion<T>) -> Void,
                       completion: @escaping Completion<T>) {
        // The token endpoint is how tokens are obtained: it never carries one, and never retries.
        if urlString.hasSuffix("/auth/token") {
            setAuth(nil)
            attempt(completion)
            return
        }
        let sent = TokenStore.shared.accessToken
        setAuth(sent)
        attempt { result in
            guard case .failure(.error(let status, _, let response, _)) = result else { return completion(result) }
            if status == 429 {
                let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
                DispatchQueue.global().asyncAfter(deadline: .now() + RetryAfter.delaySeconds(header)) { attempt(completion) }
            } else if status == 401, let sent {
                Task {
                    switch await V2Auth.shared.refresh(staleAccess: sent) {
                    case .ok:
                        setAuth(TokenStore.shared.accessToken)
                        attempt(completion)
                    case .rejected:
                        TokenStore.shared.clear(notify: true)   // the session is over
                        completion(result)
                    case .network, .cancelled, .unavailable:
                        completion(result)
                    }
                }
            } else {
                completion(result)
            }
        }
    }
}

final class BearerRequestBuilder<T>: URLSessionRequestBuilder<T> {
    private func baseExecute(_ queue: DispatchQueue, _ completion: @escaping Completion<T>) {
        super.execute(queue, completion)
    }

    @discardableResult
    override func execute(_ apiResponseQueue: DispatchQueue = FBAApiAPI.apiResponseQueue,
                          _ completion: @escaping (_ result: Swift.Result<Response<T>, ErrorResponse>) -> Void) -> RequestTask {
        BearerRetry.run(urlString: URLString,
                        setAuth: { [self] token in headers["Authorization"] = token.map { "Bearer \($0)" } },
                        attempt: { [self] done in baseExecute(apiResponseQueue, done) },
                        completion: completion)
        return requestTask
    }
}

final class BearerDecodableRequestBuilder<T: Decodable>: URLSessionDecodableRequestBuilder<T> {
    private func baseExecute(_ queue: DispatchQueue, _ completion: @escaping Completion<T>) {
        super.execute(queue, completion)
    }

    @discardableResult
    override func execute(_ apiResponseQueue: DispatchQueue = FBAApiAPI.apiResponseQueue,
                          _ completion: @escaping (_ result: Swift.Result<Response<T>, ErrorResponse>) -> Void) -> RequestTask {
        BearerRetry.run(urlString: URLString,
                        setAuth: { [self] token in headers["Authorization"] = token.map { "Bearer \($0)" } },
                        attempt: { [self] done in baseExecute(apiResponseQueue, done) },
                        completion: completion)
        return requestTask
    }
}
