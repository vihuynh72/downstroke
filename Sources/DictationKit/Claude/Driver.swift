import Foundation

/// A model that answers, one conversation for each request. Everything that is particular to one provider stays behind this.
public protocol Driver: Sendable {
    /// Sends one message, with a picture (JPEG) if there is one. The answer arrives in pieces while it is being written, and the
    /// stream ends with it. When nobody reads the stream any more, the model is told to stop, and the next message can follow at once.
    func look(_ message: String, picture: Data?) -> AsyncThrowingStream<String, Error>
    /// Ends the conversation and frees what it used. A reader can still have pieces waiting, so it has to check before it acts.
    func end()
    /// Whether it can still answer.
    var isRunning: Bool { get }
}

extension Driver {
    public var isRunning: Bool { true }
}

/// Hands out drivers of one model. It keeps the next one ready, because a cold one needs seconds for its first answer.
public protocol DriverSource: Sendable {
    /// Gets the next one ready. Harmless when there already is one.
    func warmUp() async
    /// A new conversation.
    func next() async throws -> any Driver
}

/// One line each. The first sentence says what is wrong, and the second what to do about it.
public enum DriverError: LocalizedError, Equatable {
    /// The program or the key that this model needs is not there. Holds what to do about it.
    case missing(String)
    /// The plan or the budget is used up. Holds until when, if that is known.
    case limit(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .missing(let text), .limit(let text), .failed(let text): text
        }
    }
}
