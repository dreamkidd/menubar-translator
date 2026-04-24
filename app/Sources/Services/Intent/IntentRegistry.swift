import Foundation

struct IntentRegistry: Sendable {
    private let handlers: [Intent: any IntentHandler]

    init(handlers: [any IntentHandler]) {
        var dict: [Intent: any IntentHandler] = [:]
        for h in handlers {
            dict[h.intent] = h
        }
        self.handlers = dict
    }

    func handler(for intent: Intent) -> (any IntentHandler)? {
        handlers[intent]
    }
}
