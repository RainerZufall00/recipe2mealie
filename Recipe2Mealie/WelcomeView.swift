import AuthenticationServices
import MealieKit
import SwiftUI

/// First launch: connect to a Mealie server.
struct WelcomeView: View {
    @Environment(MealieAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    enum Method: String, CaseIterable, Identifiable {
        case token = "API-Token"
        case password = "Passwort"
        var id: Self { self }

        var title: String {
            switch self {
            case .token: String(localized: "API-Token")
            case .password: String(localized: "Passwort")
            }
        }
    }

    @State private var server = ""
    @State private var headers: [HTTPHeader] = []
    @State private var method = Method.token
    @State private var token = ""
    @State private var username = ""
    @State private var password = ""
    @State private var saveToICloud = false
    @State private var isConnecting = false
    @State private var error: String?
    @State private var formWidth: CGFloat = 0
    @State private var oidc = MealieAccount.OIDCSupport.unavailable

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 14) {
                        Image("AppLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 96, height: 96)
                            .clipShape(.rect(cornerRadius: 24))
                        Text("Recipe2Mealie")
                            .font(.largeTitle.bold())
                            .fontDesign(.serif)
                        Text("Rezepte aus Videos, Webseiten, Fotos und Text mit einem Tipp in dein Mealie holen.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .listRowBackground(Color.clear)

                if let saved = account.iCloudLogin {
                    Section {
                        Button {
                            Task { await connectFromICloud() }
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Aus iCloud übernehmen")
                                    Text(savedLoginDescription(saved))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "icloud.and.arrow.down")
                            }
                        }
                        .disabled(isConnecting)
                    } footer: {
                        Text("Server und API-Token aus deinem iCloud-Schlüsselbund, gesichert auf einem deiner Geräte.")
                    }
                }

                Section {
                    TextField("mealie.example.com", text: $server)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Server")
                } footer: {
                    if case .needsNewerMealie(let provider) = oidc {
                        Text("Für die Anmeldung mit \(provider) braucht die App Mealie 3.23 oder neuer.")
                    }
                }

                Section {
                    DisclosureGroup("Eigene HTTP-Header") {
                        Text("Nur nötig, wenn dein Server hinter einem Dienst wie Cloudflare Access steht. Die App schickt die Header mit jeder Anfrage an deinen Mealie-Server und sichert sie im Schlüsselbund.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        HeaderFields(headers: $headers)
                    }
                }

                if case .available(let provider) = oidc {
                    Section {
                        Button {
                            Task { await connectWithOIDC() }
                        } label: {
                            Label("Mit \(provider) anmelden", systemImage: "person.badge.key")
                        }
                        .disabled(isConnecting)
                    } footer: {
                        Text("Öffnet die Anmeldung im Browser. Im Anbieter muss bei Mealie einmalig diese Callback-URL erlaubt sein: `\(OIDCAuthorization.redirectURI)`")
                    }
                }

                Section {
                    Picker("Anmeldung", selection: $method) {
                        ForEach(Method.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                    switch method {
                    case .token:
                        SecureField("API-Token", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    case .password:
                        TextField("Benutzername oder E-Mail", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Passwort", text: $password)
                            .textContentType(.password)
                    }
                } footer: {
                    switch method {
                    case .token:
                        Text("Einen API-Token erstellst du in Mealie unter **Profil → API-Tokens**. Er wird sicher im Schlüsselbund gespeichert.")
                    case .password:
                        Text("Dein Passwort wird nicht gespeichert. Die App legt damit einen eigenen API-Token in Mealie an.")
                    }
                }

                Section {
                    Toggle("Im iCloud-Schlüsselbund sichern", isOn: $saveToICloud)
                } footer: {
                    Text("Deine anderen Geräte mit demselben Apple Account können sich dann ohne erneute Eingabe verbinden.")
                }

                Section {
                    Button {
                        Task { await connect() }
                    } label: {
                        HStack {
                            Spacer()
                            if isConnecting { ProgressView() } else { Text("Verbinden").font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(!canConnect || isConnecting)
                }

                Section {
                    Button("Ohne Server ausprobieren") { account.startDemo() }
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            // Keep the form readable on iPad while it, and its scroll bar, span the whole screen.
            .contentMargins(.horizontal, formWidth > 600 ? (formWidth - 560) / 2 : nil, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { formWidth = $0 }
            .task { account.refreshICloudLogin() }
            .task(id: [server] + headers.flatMap { [$0.name, $0.value] }) {
                // Wait until the address is typed out before asking the server.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                let support = await account.oidcSupport(server: server, headers: headers)
                if !Task.isCancelled { oidc = support }
            }
            .onChange(of: scenePhase) { _, phase in
                // iCloud Keychain may sync the login while the app is in the background.
                if phase == .active { account.refreshICloudLogin() }
            }
            .alert("Verbindung fehlgeschlagen", isPresented: .constant(error != nil)) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    private var canConnect: Bool {
        guard MealieClient.normalizedServerURL(server) != nil else { return false }
        switch method {
        case .token: return !token.isEmpty
        case .password: return !username.isEmpty && !password.isEmpty
        }
    }

    private func connect() async {
        // Signing in replaces this view, so read its state before that happens.
        let saveToICloud = saveToICloud
        isConnecting = true
        defer { isConnecting = false }
        do {
            _ = try await account.checkServer(server, headers: headers)
            switch method {
            case .token: try await account.signIn(server: server, headers: headers, apiToken: token)
            case .password: try await account.signIn(server: server, headers: headers, username: username, password: password)
            }
            // Empty the secure fields before the view goes away, so iOS doesn't offer to save them.
            token = ""
            password = ""
            if saveToICloud { account.setSavedToICloud(true) }
        } catch let urlError as URLError {
            error = String(localized: "Der Server ist nicht erreichbar (\(urlError.localizedDescription)). Stimmt die Adresse?")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func connectWithOIDC() async {
        let saveToICloud = saveToICloud
        isConnecting = true
        defer { isConnecting = false }
        do {
            let authorization = try await account.startOIDCSignIn(server: server, headers: headers)
            let callback = try await webAuthenticationSession.authenticate(
                using: authorization.url,
                callback: .customScheme(OIDCAuthorization.callbackScheme),
                additionalHeaderFields: [:]
            )
            try await account.finishOIDCSignIn(authorization, callback: callback, headers: headers)
            if saveToICloud { account.setSavedToICloud(true) }
        } catch let sessionError as ASWebAuthenticationSessionError where sessionError.code == .canceledLogin {
            // The user closed the browser.
        } catch let urlError as URLError {
            error = String(localized: "Der Server ist nicht erreichbar (\(urlError.localizedDescription)). Stimmt die Adresse?")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func savedLoginDescription(_ login: MealieAccount.ICloudLogin) -> String {
        let host = login.server.host() ?? login.server.absoluteString
        guard let user = login.user?.displayName else { return host }
        return "\(host) · \(user)"
    }

    private func connectFromICloud() async {
        isConnecting = true
        defer { isConnecting = false }
        do {
            try await account.signInFromICloud()
        } catch let urlError as URLError {
            error = String(localized: "Der Server ist nicht erreichbar (\(urlError.localizedDescription)). Stimmt die Adresse?")
        } catch {
            self.error = error.localizedDescription
        }
    }
}
