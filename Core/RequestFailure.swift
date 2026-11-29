import Foundation

public enum RequestFailure {
    public static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let value = error as NSError
        return value.domain == NSURLErrorDomain && value.code == URLError.cancelled.rawValue
    }
}
