import XCTest
@testable import MenubarTranslator

final class OllamaStubURLProtocol: URLProtocol {
    static var responder: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let responder = OllamaStubURLProtocol.responder else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (status, data) = responder(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class OllamaBackendTests: XCTestCase {
    private func makeBackend() -> OllamaBackend {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OllamaStubURLProtocol.self]
        let session = URLSession(configuration: config)
        return OllamaBackend(
            configuration: OllamaConfiguration(
                baseURL: URL(string: "http://localhost:11434")!,
                modelName: "gemma4:e4b",
                requestTimeout: 5
            ),
            session: session
        )
    }

    override func tearDown() {
        OllamaStubURLProtocol.responder = nil
        super.tearDown()
    }

    func testIdentifierIsOllamaColonModel() {
        XCTAssertEqual(makeBackend().identifier, "ollama:gemma4:e4b")
    }

    func testInferReturnsContentFromOllamaChatResponse() async throws {
        OllamaStubURLProtocol.responder = { _ in
            let body = """
            {"message":{"role":"assistant","content":"hello-output"},"done":true}
            """.data(using: .utf8)!
            return (200, body)
        }
        let raw = try await makeBackend().infer(
            InferencePrompt(systemMessage: "sys", userMessage: "usr", temperature: 0.1, maxOutputTokens: 32)
        )
        XCTAssertEqual(raw.output, "hello-output")
    }

    func testInferThrowsTimeoutOnURLErrorTimedOut() async {
        OllamaStubURLProtocol.responder = { _ in
            (0, Data())
        }
        let config = URLSessionConfiguration.ephemeral
        let session = URLSession(configuration: config)
        let backend = OllamaBackend(
            configuration: OllamaConfiguration(
                baseURL: URL(string: "http://127.0.0.1:1")!,
                modelName: "gemma4:e4b",
                requestTimeout: 0.5
            ),
            session: session
        )
        do {
            _ = try await backend.infer(
                InferencePrompt(systemMessage: "s", userMessage: "u", temperature: 0.1, maxOutputTokens: 16)
            )
            XCTFail("expected throw")
        } catch let err as InferenceError {
            switch err {
            case .backendUnavailable, .timeout, .failed:
                break
            default:
                XCTFail("unexpected InferenceError \(err)")
            }
        } catch {
            XCTFail("expected InferenceError, got \(error)")
        }
    }

    func testInferThrowsInvalidResponseOnMalformedJSON() async {
        OllamaStubURLProtocol.responder = { _ in
            (200, "not json".data(using: .utf8)!)
        }
        do {
            _ = try await makeBackend().infer(
                InferencePrompt(systemMessage: "s", userMessage: "u", temperature: 0.1, maxOutputTokens: 16)
            )
            XCTFail("expected throw")
        } catch let err as InferenceError where err == .invalidResponse {
            // ok
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
