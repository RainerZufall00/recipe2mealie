import Foundation
import Observation

/// The signed-in Mealie server. Shared by the app and the share extension.
@MainActor
@Observable
public final class MealieAccount {
    public private(set) var api: (any MealieAPI)?
    public private(set) var user: MealieUser?

    public var importOptions: ImportOptions {
        didSet { Self.saveOptions(importOptions) }
    }

    public var isSignedIn: Bool { api != nil }
    public var serverURL: URL? { api?.serverURL }

    private static let serverKey = "serverURL"
    private static let userKey = "user"
    private static let optionsKey = "importOptions"
    private static let tokenAccount = "apiToken"
    private static let loginAccount = "login"

    /// Server plus token in one Keychain item, so the share extension can sign in even when
    /// App Groups aren't available (free developer accounts).
    private struct StoredLogin: Codable {
        var server: URL
        var token: String
        var user: MealieUser?
        /// Nil in logins saved before 1.3.
        var headers: [HTTPHeader]?

        var client: MealieClient {
            MealieClient(serverURL: server, token: token, session: .mealie(headers: headers ?? []))
        }
    }

    public init() {
        importOptions = Self.loadOptions()
        user = AppGroup.defaults.data(forKey: Self.userKey)
            .flatMap { try? JSONDecoder().decode(MealieUser.self, from: $0) }
        if let stored = Self.loadLogin() {
            api = stored.client
            user = stored.user ?? user
        } else if let server = AppGroup.defaults.url(forKey: Self.serverKey),
                  let token = KeychainStore.shared.read(account: Self.tokenAccount) {
            // A login from an earlier version: move it to the shared Keychain item so the
            // share extension can see it too.
            api = MealieClient(serverURL: server, token: token)
            Self.saveLogin(StoredLogin(server: server, token: token, user: user))
            if Self.loadLogin() != nil {
                KeychainStore.shared.delete(account: Self.tokenAccount)
            }
        }
        refreshICloudLogin()
    }

    /// For previews and tests.
    public init(api: any MealieAPI, user: MealieUser? = nil) {
        self.api = api
        self.user = user
        importOptions = ImportOptions()
    }

    public private(set) var isDemo = false

    /// A login saved to iCloud Keychain, by this device or another one.
    public struct ICloudLogin: Hashable, Sendable {
        public var server: URL
        public var user: MealieUser?
        /// Whether this device is signed in with it.
        public var isCurrent: Bool
    }

    /// The login in iCloud Keychain, if any. Call `refreshICloudLogin()` to pick up changes
    /// synced from other devices.
    public private(set) var iCloudLogin: ICloudLogin?

    public var isSavedToICloud: Bool { iCloudLogin?.isCurrent == true }

    public func refreshICloudLogin() {
        guard let saved = Self.loadLogin(from: .iCloud) else {
            iCloudLogin = nil
            return
        }
        let current = isDemo ? nil : Self.loadLogin()
        iCloudLogin = ICloudLogin(server: saved.server, user: saved.user,
                                  isCurrent: current?.server == saved.server && current?.token == saved.token)
    }

    /// Saves this device's login to iCloud Keychain, replacing any saved one, or removes it
    /// from iCloud Keychain on all devices.
    public func setSavedToICloud(_ save: Bool) {
        if save {
            if let login = Self.loadLogin(), !isDemo { Self.saveLogin(login, to: .iCloud) }
        } else {
            KeychainStore.iCloud.delete(account: Self.loginAccount)
        }
        refreshICloudLogin()
    }

    /// Signs in with the login saved in iCloud Keychain.
    public func signInFromICloud() async throws {
        guard let saved = Self.loadLogin(from: .iCloud) else { throw MealieError.unauthorized }
        try await finishSignIn(serverURL: saved.server, token: saved.token, headers: saved.headers ?? [])
    }

    /// Try the app without a server. Nothing is stored.
    public func startDemo() {
        let demo = DemoMealieAPI()
        api = demo
        isDemo = true
        Task { user = try? await demo.currentUser() }
    }

    public func signIn(server: String, headers: [HTTPHeader], apiToken: String) async throws {
        guard let url = MealieClient.normalizedServerURL(server) else { throw MealieError.invalidServerURL }
        try await finishSignIn(serverURL: url, token: apiToken.trimmingCharacters(in: .whitespacesAndNewlines),
                               headers: headers)
    }

    public func signIn(server: String, headers: [HTTPHeader], username: String, password: String) async throws {
        guard let url = MealieClient.normalizedServerURL(server) else { throw MealieError.invalidServerURL }
        let token = try await MealieClient.signIn(serverURL: url, username: username, password: password,
                                                  session: .mealie(headers: headers))
        try await finishSignIn(serverURL: url, token: token, headers: headers)
    }

    /// Whether the server offers sign-in through its OIDC provider, and under which name.
    public enum OIDCSupport: Equatable, Sendable {
        case unavailable
        /// OIDC is set up, but Mealie is too old for app sign-ins.
        case needsNewerMealie(provider: String)
        case available(provider: String)
    }

    public func oidcSupport(server: String, headers: [HTTPHeader]) async -> OIDCSupport {
        let session = URLSession.mealie(headers: headers)
        guard let url = MealieClient.normalizedServerURL(server),
              let info = try? await MealieClient.appInfo(serverURL: url, session: session),
              info.enableOidc == true else { return .unavailable }
        let provider = info.oidcProviderName?.nilIfBlank ?? "OIDC"
        guard (try? await MealieClient.oidcConfig(serverURL: url, session: session)) != nil else {
            return .needsNewerMealie(provider: provider)
        }
        return .available(provider: provider)
    }

    /// Prepares an OIDC sign-in. Open its `url` in the system browser, then pass the redirect it
    /// ends on to `finishOIDCSignIn`.
    public func startOIDCSignIn(server: String, headers: [HTTPHeader]) async throws -> OIDCAuthorization {
        guard let url = MealieClient.normalizedServerURL(server) else { throw MealieError.invalidServerURL }
        guard let config = try await MealieClient.oidcConfig(serverURL: url, session: .mealie(headers: headers)) else {
            throw MealieError.oidcUnavailable
        }
        return try OIDCAuthorization(serverURL: url, config: config)
    }

    public func finishOIDCSignIn(_ authorization: OIDCAuthorization, callback: URL, headers: [HTTPHeader]) async throws {
        let token = try await MealieClient.signIn(with: authorization, callback: callback,
                                                  session: .mealie(headers: headers))
        try await finishSignIn(serverURL: authorization.serverURL, token: token, headers: headers)
    }

    /// Checks that the server is reachable and actually Mealie.
    public func checkServer(_ server: String, headers: [HTTPHeader]) async throws -> MealieAppInfo {
        guard let url = MealieClient.normalizedServerURL(server) else { throw MealieError.invalidServerURL }
        return try await MealieClient.appInfo(serverURL: url, session: .mealie(headers: headers))
    }

    /// The extra headers sent to the current server.
    public var headers: [HTTPHeader] { isDemo ? [] : Self.loadLogin()?.headers ?? [] }

    /// Changes the extra headers, if the server still answers with them.
    public func setHeaders(_ headers: [HTTPHeader]) async throws {
        guard !isDemo, let login = Self.loadLogin() else { return }
        try await finishSignIn(serverURL: login.server, token: login.token, headers: headers)
    }

    /// The version of the current server, for feedback.
    public func serverVersion() async -> String? {
        guard !isDemo, let serverURL else { return nil }
        return try? await MealieClient.appInfo(serverURL: serverURL, session: .mealie(headers: headers)).version
    }

    public func refreshUser() async {
        guard let api, let user = try? await api.currentUser() else { return }
        setUser(user)
    }

    public func signOut() {
        KeychainStore.shared.delete(account: Self.loginAccount)
        KeychainStore.shared.delete(account: Self.tokenAccount)
        AppGroup.defaults.removeObject(forKey: Self.serverKey)
        AppGroup.defaults.removeObject(forKey: Self.userKey)
        ImportHistory.clear()
        api = nil
        user = nil
        isDemo = false
        // The copy in iCloud Keychain stays, so the other devices remain signed in.
        refreshICloudLogin()
    }

    public func webURL(forRecipe slug: String) -> URL? {
        api?.webURL(for: slug, groupSlug: user?.groupSlug)
    }

    private func finishSignIn(serverURL: URL, token: String, headers: [HTTPHeader]) async throws {
        guard !token.isEmpty else { throw MealieError.unauthorized }
        let usable = headers.filter(\.isUsable).map(\.trimmed)
        var login = StoredLogin(server: serverURL, token: token, headers: usable.isEmpty ? nil : usable)
        let client = login.client
        let user = try await client.currentUser()
        login.user = user
        Self.saveLogin(login)
        AppGroup.defaults.set(serverURL, forKey: Self.serverKey)
        api = client
        isDemo = false
        refreshICloudLogin()
        setUser(user)
    }

    private static func loadLogin(from store: KeychainStore = .shared) -> StoredLogin? {
        guard let json = store.read(account: loginAccount) else { return nil }
        return try? JSONDecoder().decode(StoredLogin.self, from: Data(json.utf8))
    }

    private static func saveLogin(_ login: StoredLogin, to store: KeychainStore = .shared) {
        guard let data = try? JSONEncoder().encode(login) else { return }
        store.save(String(decoding: data, as: UTF8.self), account: loginAccount)
    }

    private func setUser(_ user: MealieUser) {
        self.user = user
        AppGroup.defaults.set(try? JSONEncoder().encode(user), forKey: Self.userKey)
        if var login = Self.loadLogin() {
            login.user = user
            Self.saveLogin(login)
            if isSavedToICloud { Self.saveLogin(login, to: .iCloud) }
        }
    }

    private static func loadOptions() -> ImportOptions {
        AppGroup.defaults.data(forKey: optionsKey)
            .flatMap { try? JSONDecoder().decode(ImportOptions.self, from: $0) } ?? ImportOptions()
    }

    private static func saveOptions(_ options: ImportOptions) {
        AppGroup.defaults.set(try? JSONEncoder().encode(options), forKey: optionsKey)
    }
}
