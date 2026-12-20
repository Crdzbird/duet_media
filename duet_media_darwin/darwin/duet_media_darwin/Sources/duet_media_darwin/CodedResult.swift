#if os(iOS)
    import Flutter
#elseif os(macOS)
    import FlutterMacOS
#endif
import Foundation

extension Result where Failure == Error {
    /// This result with an error that has a code an app can compare. An error
    /// without one gets [code] instead of its whole description.
    func coded(_ code: String) -> Result<Success, Error> {
        mapError { error in
            if error is PigeonError || error is FlutterError { return error }
            return PigeonError(
                code: code, message: error.localizedDescription, details: nil)
        }
    }
}
