import XCTest
@testable import MenubarTranslator

final class BackendFactoryTests: XCTestCase {
    @MainActor
    func testReturnsOllamaBackendWhenModelEnvVarSet() {
        let manager = ModelManager()
        let env = [
            "MENUBAR_TRANSLATOR_OLLAMA_MODEL": "gemma4:e4b",
            "MENUBAR_TRANSLATOR_OLLAMA_URL": "http://localhost:11434"
        ]
        let backend = BackendFactory.makeDefaultBackend(environment: env, modelManager: manager)
        XCTAssertEqual(backend.identifier, "ollama:gemma4:e4b")
    }

    @MainActor
    func testReturnsMockBackendWhenNoModelEnvVar() {
        let manager = ModelManager()
        let backend = BackendFactory.makeDefaultBackend(environment: [:], modelManager: manager)
        XCTAssertEqual(backend.identifier, "mock:echo")
        if case .unavailable = manager.status {
            // expected
        } else {
            XCTFail("expected manager to be marked unavailable")
        }
    }
}
