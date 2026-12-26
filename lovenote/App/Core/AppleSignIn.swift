import AuthenticationServices
import CryptoKit
import FirebaseAuth
import UIKit

/// Sign in with Apple, bridged to Firebase Authentication.
@MainActor
final class AppleSignIn: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    struct Result {
        var credential: AuthCredential
        /// Apple shares the name only the first time.
        var name: String?
        var authorizationCode: String?
    }

    private var continuation: CheckedContinuation<ASAuthorization, Error>?

    /// Also used to confirm identity before deleting the account.
    func run() async throws -> Result {
        let nonce = Self.randomNonce()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()

        let authorization = try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
              let token = apple.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { throw LoveError.unknown }
        return Result(
            credential: OAuthProvider.appleCredential(withIDToken: token, rawNonce: nonce, fullName: apple.fullName),
            name: apple.fullName?.givenName,
            authorizationCode: apple.authorizationCode.flatMap { String(data: $0, encoding: .utf8) })
    }

    private static func randomNonce() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &generator)) }.joined()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        continuation?.resume(returning: authorization)
        continuation = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        continuation?.resume(throwing: (error as? ASAuthorizationError)?.code == .canceled ? CancellationError() : error)
        continuation = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
