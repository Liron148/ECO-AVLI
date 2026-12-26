import FirebaseAuth
import FirebaseCore
import FirebaseDatabase
import FirebaseFunctions
import FirebaseStorage
import Foundation

/// One Firebase connection. The app uses a single instance; the integration tests create two of
/// them to act as two phones.
final class Backend: @unchecked Sendable {
    static let region = "europe-west1"

    let app: FirebaseApp
    let auth: Auth
    let database: Database
    let storage: Storage
    let functions: Functions
    let apiBaseURL: URL
    let usesEmulator: Bool

    init(app: FirebaseApp, emulatorHost: String? = nil) {
        self.app = app
        auth = Auth.auth(app: app)
        database = Database.database(app: app)
        storage = Storage.storage(app: app)
        functions = Functions.functions(app: app, region: Self.region)
        storage.maxUploadRetryTime = 30
        storage.maxDownloadRetryTime = 30
        let project = app.options.projectID ?? ""
        if let host = emulatorHost {
            auth.useEmulator(withHost: host, port: 9099)
            database.useEmulator(withHost: host, port: 9000)
            storage.useEmulator(withHost: host, port: 9199)
            functions.useEmulator(withHost: host, port: 5001)
            apiBaseURL = URL(string: "http://\(host):5001/\(project)/\(Self.region)/api")!
            usesEmulator = true
        } else {
            apiBaseURL = URL(string: "https://\(Self.region)-\(project).cloudfunctions.net/api")!
            usesEmulator = false
        }
    }

    /// The configuration file the owner downloads from the Firebase console. nil when it is missing.
    static func live() -> Backend? {
        #if DEBUG
        if let host = ProcessInfo.processInfo.environment["LN_EMULATOR_HOST"] {
            FirebaseApp.configure(options: emulatorOptions())
            return Backend(app: FirebaseApp.app()!, emulatorHost: host)
        }
        #endif
        guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path) else { return nil }
        if options.databaseURL == nil {
            // The file was downloaded before the database existed; this is its address in our region.
            options.databaseURL = "https://\(options.projectID ?? "")-default-rtdb.\(region).firebasedatabase.app"
        }
        FirebaseApp.configure(options: options)
        let backend = Backend(app: FirebaseApp.app()!)
        backend.database.isPersistenceEnabled = true // the last data stays available offline
        return backend
    }

    #if DEBUG
    static func emulatorOptions() -> FirebaseOptions {
        let options = FirebaseOptions(googleAppID: "1:123456789012:ios:0123456789abcdef", gcmSenderID: "123456789012")
        options.projectID = "demo-lovenote"
        options.apiKey = "AIzaSyA-emulator-only-not-a-real-key-000"
        options.databaseURL = "https://demo-lovenote-default-rtdb.firebaseio.com"
        options.storageBucket = "demo-lovenote.appspot.com"
        return options
    }
    #endif

    var uid: String? { auth.currentUser?.uid }

    func ref(_ path: String) -> DatabaseReference { database.reference(withPath: path) }

    /// The couple id lives in the signed token as well; Storage checks it there.
    func refreshToken() async throws { _ = try await auth.currentUser?.getIDTokenResult(forcingRefresh: true) }

    @discardableResult
    func call(_ name: String, _ data: [String: Any] = [:]) async throws -> [String: Any] {
        let callable = functions.httpsCallable(name)
        callable.timeoutInterval = 30
        do {
            return try await callable.call(data).data as? [String: Any] ?? [:]
        } catch let error as NSError where error.domain == FunctionsErrorDomain {
            throw LoveError(functionError: error)
        }
    }
}

/// Errors with a text for people, not for programmers.
enum LoveError: LocalizedError, Equatable {
    case offline, badCode, ownCode, alreadyPaired, tooManyAttempts, imageTooLarge, unknown

    init(functionError error: NSError) {
        switch error.localizedDescription {
        case "invalid-code": self = .badCode
        case "own-code": self = .ownCode
        case "already-paired": self = .alreadyPaired
        case "too-many-attempts": self = .tooManyAttempts
        default: self = error.code == FunctionsErrorCode.unavailable.rawValue ? .offline : .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .offline: "אין חיבור לאינטרנט. בודקים את הרשת ומנסים שוב."
        case .badCode: "הקוד לא נכון או שפג תוקפו. אפשר לבקש קוד חדש."
        case .ownCode: "זה הקוד שלך. צריך להזין אותו בטלפון השני."
        case .alreadyPaired: "אחד מכם כבר מחובר לבן או בת זוג."
        case .tooManyAttempts: "היו יותר מדי ניסיונות. מנסים שוב בעוד שעה."
        case .imageTooLarge: "הציור כבד מדי לשליחה."
        case .unknown: "משהו השתבש. מנסים שוב בעוד רגע."
        }
    }

    static func message(_ error: Error) -> String {
        if let error = error as? LoveError { return error.localizedDescription }
        return (error as? URLError) != nil ? LoveError.offline.localizedDescription : LoveError.unknown.localizedDescription
    }
}
