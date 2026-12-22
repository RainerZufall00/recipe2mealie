import MealieKit
import SwiftUI

/// Form rows for extra HTTP headers, for a server behind a proxy like Cloudflare Access.
struct HeaderFields: View {
    @Binding var headers: [HTTPHeader]

    var body: some View {
        ForEach($headers) { $header in
            VStack(alignment: .leading, spacing: 8) {
                TextField("Name", text: $header.name)
                    .font(.headline)
                TextField("Wert", text: $header.value)
                if !header.isIncomplete, !header.isUsable {
                    Text("Wird nicht mitgeschickt: Der Name ist ungültig, oder die App setzt diesen Header selbst.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .keyboardType(.asciiCapable)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        }
        .onDelete { headers.remove(atOffsets: $0) }

        Button("Header hinzufügen", systemImage: "plus") { headers.append(HTTPHeader()) }
    }
}

/// Changes the extra headers of the current server, e.g. after a service token was renewed.
struct HeadersView: View {
    @Environment(MealieAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var headers: [HTTPHeader] = []
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                HeaderFields(headers: $headers)
            } footer: {
                Text("Nur nötig, wenn dein Server hinter einem Dienst wie Cloudflare Access steht. Die App schickt die Header mit jeder Anfrage an deinen Mealie-Server und sichert sie im Schlüsselbund.")
            }
        }
        .navigationTitle("Eigene HTTP-Header")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Sichern", systemImage: "checkmark") { Task { await save() } }
                    .disabled(isSaving)
            }
        }
        .onAppear { headers = account.headers }
        .alert("Verbindung fehlgeschlagen", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await account.setHeaders(headers)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
