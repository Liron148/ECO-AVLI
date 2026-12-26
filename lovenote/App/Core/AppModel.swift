import FirebaseAuth
import FirebaseDatabase
import SwiftUI
import UserNotifications
import WidgetKit

/// Who is signed in, whether they are paired, and which screen that means.
@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case needsSetup, loading, signedOut, needsProfile, needsPartner, ready }

    private(set) var phase: Phase = .loading
    private(set) var profile: Profile?
    private(set) var space: CoupleSpace?
    /// A screen requested from outside: widget, notification or link.
    var link: DeepLink?
    var suggestedName = ""

    @ObservationIgnored let backend: Backend?
    @ObservationIgnored private var authHandle: AuthStateDidChangeListenerHandle?
    @ObservationIgnored private var userObserver: (DatabaseReference, DatabaseHandle)?
    @ObservationIgnored private var pushToken: String?
    @ObservationIgnored private let apple = AppleSignIn()

    init(backend: Backend?) {
        self.backend = backend
        guard let backend else {
            phase = .needsSetup
            return
        }
        SharedStore.shared.apiBaseURL = backend.apiBaseURL
        authHandle = backend.auth.addStateDidChangeListener { [weak self] _, user in
            MainActor.assumeIsolated { self?.userChanged(user?.uid) }
        }
    }

    // MARK: Account state

    private func userChanged(_ uid: String?) {
        if let (ref, handle) = userObserver { ref.removeObserver(withHandle: handle) }
        userObserver = nil
        closeSpace()
        guard let backend, let uid else {
            profile = nil
            phase = .signedOut
            return
        }
        phase = .loading
        let ref = backend.ref("users/\(uid)")
        ref.keepSynced(true)
        let handle = ref.observe(.value) { [weak self] snapshot in
            MainActor.assumeIsolated { self?.userUpdated(uid, snapshot) }
        }
        userObserver = (ref, handle)
        registerDevice()
    }

    private func userUpdated(_ uid: String, _ snapshot: DataSnapshot) {
        profile = Profile(snapshot.childSnapshot(forPath: "profile"))
        let coupleId = snapshot.childSnapshot(forPath: "coupleId").value as? String
        guard profile != nil else {
            closeSpace()
            phase = .needsProfile
            return
        }
        guard let coupleId else {
            if space != nil { // unpaired, possibly from the other phone
                closeSpace()
                forgetCoupleData(uid)
            }
            phase = .needsPartner
            return
        }
        if space?.coupleId == coupleId { phase = .ready; return }
        Task { await openSpace(coupleId, uid) }
    }

    private func openSpace(_ coupleId: String, _ uid: String) async {
        guard let backend else { return }
        let members = backend.ref("couples/\(coupleId)/members")
        // Works offline from the local copy after the first time.
        let snapshot: DataSnapshot = await withCheckedContinuation { continuation in
            members.observeSingleEvent(of: .value) { continuation.resume(returning: $0) }
        }
        let ids = (snapshot.value as? [String: Bool])?.keys.map { $0 } ?? []
        guard let partnerId = ids.first(where: { $0 != uid }), space?.coupleId != coupleId, backend.uid == uid else { return }
        backend.ref("couples/\(coupleId)").keepSynced(true)
        closeSpace()
        space = CoupleSpace(backend: backend, coupleId: coupleId, uid: uid, partnerId: partnerId)
        phase = .ready
        Task { try? await backend.refreshToken() }
        registerDevice()
        await refreshWidget()
    }

    private func closeSpace() {
        space?.stop()
        space = nil
    }

    private func forgetCoupleData(_ uid: String) {
        SharedStore.shared.clear()
        NoteImages.eraseAll()
        Outbox.erase(uid: uid)
        try? FileManager.default.removeItem(at: Self.draftURL)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static let draftURL = URL.applicationSupportDirectory.appending(path: "draft.json")

    // MARK: Actions

    func signInWithApple() async throws {
        guard let backend else { return }
        let result = try await apple.run()
        suggestedName = result.name ?? suggestedName
        try await backend.auth.signIn(with: result.credential)
    }

    #if DEBUG
    /// Exists only in debug builds and only when connected to the local emulator (automated tests).
    var allowsTestSignIn: Bool { backend?.usesEmulator == true }

    func testSignIn() async throws {
        guard let backend, backend.usesEmulator else { return }
        try await backend.auth.createUser(withEmail: "\(UUID().uuidString.lowercased())@test.dev", password: "password")
    }
    #endif

    func saveProfile(name: String, avatar: Data?) async throws {
        guard let backend, let uid = backend.uid else { return }
        var value: [String: Any] = ["name": String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)),
                                    "updatedAt": ServerValue.timestamp()]
        if let avatar { value["avatar"] = avatar.base64EncodedString() }
        try await backend.ref("users/\(uid)/profile").setValue(value)
    }

    func createInvite() async throws -> (code: String, expires: Date) {
        guard let backend else { throw LoveError.unknown }
        let result = try await backend.call("createInvite")
        guard let code = result["code"] as? String, let expires = result["expiresAt"] as? Double else { throw LoveError.unknown }
        return (code, Date(timeIntervalSince1970: expires / 1000))
    }

    func redeem(_ code: String) async throws {
        try await backend?.call("redeemInvite", ["code": code]) // the user observer does the rest
    }

    func inviteURL(_ code: String) -> URL {
        let domain = Bundle.main.object(forInfoDictionaryKey: "LNLinkDomain") as? String ?? ""
        return URL(string: "https://\(domain)/join?code=\(code)") ?? URL(string: "lovenote://join?code=\(code)")!
    }

    func unpair() async throws { try await backend?.call("unpair") }

    func signOut() async throws {
        guard let backend, let uid = backend.uid else { return }
        if let credential = DeviceCredential.load() {
            // Must succeed, or the old account's notes would keep arriving on this phone.
            try await backend.call("unregisterDevice", ["deviceId": credential.deviceId])
        }
        forgetCoupleData(uid)
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        try backend.auth.signOut()
    }

    func deleteAccount() async throws {
        guard let backend, let user = backend.auth.currentUser else { return }
        if !backend.usesEmulator {
            let result = try await apple.run()
            try await user.reauthenticate(with: result.credential)
            if let code = result.authorizationCode {
                try? await backend.auth.revokeToken(withAuthorizationCode: code)
            }
        }
        let uid = user.uid
        try await backend.call("deleteAccount")
        forgetCoupleData(uid)
        try? backend.auth.signOut()
    }

    // MARK: Push and widget

    func receivedPushToken(_ token: Data) {
        pushToken = token.map { String(format: "%02x", $0) }.joined()
        registerDevice()
    }

    private func registerDevice() {
        guard let backend, backend.uid != nil, let credential = try? DeviceCredential.loadOrCreate() else { return }
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        var data: [String: Any] = ["deviceId": credential.deviceId, "secretHash": credential.secretHash, "env": environment]
        if let pushToken { data["apnsToken"] = pushToken }
        Task {
            guard (try? await backend.call("registerDevice", data)) != nil else { return }
            if let token = SharedStore.shared.widgetToken { try? await FeedClient().register(widgetToken: token) }
            await refreshWidget()
        }
    }

    func refreshWidget() async {
        try? await FeedClient().refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func becameActive() {
        space?.outbox.sendNow()
        if profile != nil { registerDevice() }
        UNUserNotificationCenter.current().setBadgeCount(0)
    }
}
