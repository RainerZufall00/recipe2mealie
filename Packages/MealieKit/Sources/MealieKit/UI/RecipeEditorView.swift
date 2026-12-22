import SwiftUI

/// Edit a recipe in the app: title, description, times, servings, ingredients, steps, notes and tags.
/// Only changed fields are sent, so Mealie keeps everything the editor doesn't touch.
public struct RecipeEditorView: View {
    let api: any MealieAPI
    let original: Recipe
    let onSaved: (Recipe) -> Void
    /// Deletes the recipe in Mealie. Without it, the editor offers no delete button.
    let onDelete: (@MainActor () async throws -> Void)?

    @State private var draft: Draft
    @State private var isSaving = false
    @State private var isDeleting = false
    @State private var confirmingDelete = false
    @State private var error: String?
    @State private var errorTitle = ""
    @State private var editingTags = false
    @Environment(\.dismiss) private var dismiss

    public init(recipe: Recipe, api: any MealieAPI, onDelete: (@MainActor () async throws -> Void)? = nil,
                onSaved: @escaping (Recipe) -> Void) {
        self.api = api
        self.original = recipe
        self.onDelete = onDelete
        self.onSaved = onSaved
        _draft = State(initialValue: Draft(recipe: recipe))
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section(L("Rezept")) {
                    TextField(L("Titel"), text: $draft.name)
                        .font(.headline)
                    TextField(L("Beschreibung"), text: $draft.description, axis: .vertical)
                        .lineLimit(1...6)
                }

                Section(L("Angaben")) {
                    HStack {
                        Text(L("Portionen"))
                        Spacer()
                        TextField(L("z. B. 4"), text: $draft.servings)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                    }
                    LabeledTextField(label: L("Vorbereitung"), placeholder: L("z. B. 10 Minuten"), text: $draft.prepTime)
                    LabeledTextField(label: L("Kochzeit"), placeholder: L("z. B. 25 Minuten"), text: $draft.cookTime)
                    LabeledTextField(label: L("Gesamt"), placeholder: L("z. B. 35 Minuten"), text: $draft.totalTime)
                }

                Section {
                    Button {
                        editingTags = true
                    } label: {
                        HStack {
                            Text(L("Tags"))
                            Spacer()
                            Text(draft.tags.isEmpty ? L("keine") : draft.tags.map(\.name).joined(separator: ", "))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }

                EditableListSection(
                    title: L("Zutaten"),
                    addTitle: L("Zutat hinzufügen"),
                    placeholder: L("z. B. 250 g Mehl"),
                    items: $draft.ingredients
                )

                EditableListSection(
                    title: L("Zubereitung"),
                    addTitle: L("Schritt hinzufügen"),
                    placeholder: L("Was ist zu tun?"),
                    multiline: true,
                    numbered: true,
                    items: $draft.steps
                )

                EditableListSection(
                    title: L("Notizen"),
                    addTitle: L("Notiz hinzufügen"),
                    placeholder: L("Tipp, Variante, Beilage …"),
                    multiline: true,
                    items: $draft.notes
                )

                if onDelete != nil {
                    Section {
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            HStack {
                                Spacer()
                                if isDeleting { ProgressView() } else { Text(L("Rezept löschen")) }
                                Spacer()
                            }
                        }
                        .disabled(isDeleting || isSaving)
                    }
                }
            }
            .navigationTitle(L("Bearbeiten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Abbrechen"), systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(L("Sichern"), systemImage: "checkmark") { Task { await save() } }
                            .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .sheet(isPresented: $editingTags) {
                TagEditorView(api: api, selection: draft.tags) { tags in
                    draft.tags = tags
                }
            }
            .confirmationDialog(L("Rezept löschen?"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(L("Aus Mealie löschen"), role: .destructive) { Task { await delete() } }
            } message: {
                Text(L("„\(original.displayName)“ wird endgültig aus Mealie gelöscht."))
            }
            .alert(errorTitle, isPresented: .constant(error != nil)) {
                Button(L("OK")) { error = nil }
            } message: {
                Text(error ?? "")
            }
            .interactiveDismissDisabled(draft.hasChanges(from: original))
        }
    }

    private func delete() async {
        guard let onDelete else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await onDelete()
        } catch {
            errorTitle = L("Löschen fehlgeschlagen")
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        guard draft.hasChanges(from: original) else { return dismiss() }
        guard !draft.hasUnreadableServings(comparedTo: original) else {
            errorTitle = L("Portionen prüfen")
            error = L("Mealie kann nur eine Zahl speichern, zum Beispiel 4.")
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let saved = try await api.updateRecipe(slug: original.slug, changes: draft.patch(from: original))
            onSaved(saved.keepingDetails(of: original))
            dismiss()
        } catch {
            errorTitle = L("Speichern fehlgeschlagen")
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Draft

extension RecipeEditorView {
    /// The recipe as plain text fields, which is what the form edits.
    struct Draft {
        var name: String
        var description: String
        var servings: String
        var prepTime: String
        var cookTime: String
        var totalTime: String
        var ingredients: [TextItem]
        var steps: [TextItem]
        var notes: [TextItem]
        var tags: [RecipeTag]

        init(recipe: Recipe) {
            name = recipe.name ?? ""
            description = recipe.description ?? ""
            servings = recipe.servings.map { RecipeFormat.servings($0) } ?? ""
            prepTime = Self.editableDuration(recipe.prepTime)
            cookTime = Self.editableDuration(recipe.cookTime)
            totalTime = Self.editableDuration(recipe.totalTime)
            ingredients = recipe.ingredients.enumerated().map { TextItem(text: $1.text(), title: $1.title?.nilIfBlank, origin: $0) }
            steps = recipe.instructions.enumerated().map { TextItem(text: $1.text, title: $1.title?.nilIfBlank, origin: $0) }
            notes = (recipe.notes ?? []).enumerated().map { TextItem(text: $1.text ?? "", title: $1.title?.nilIfBlank, origin: $0) }
            tags = recipe.tags ?? []
        }

        func hasChanges(from recipe: Recipe) -> Bool {
            let current = Draft(recipe: recipe)
            return name != current.name || description != current.description || servings != current.servings
                || prepTime != current.prepTime || cookTime != current.cookTime || totalTime != current.totalTime
                || ingredients != current.ingredients || steps != current.steps || notes != current.notes
                || tags != current.tags
        }

        /// Mealie only stores a number; "4-6" must not end up as 0.
        func hasUnreadableServings(comparedTo recipe: Recipe) -> Bool {
            servings != Draft(recipe: recipe).servings && servings.nilIfBlank != nil && servingsNumber == nil
        }

        private var servingsNumber: Double? {
            servings.nilIfBlank.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        }

        /// ISO durations ("PT10M") are shown the way the recipe page shows them ("10 min").
        static func editableDuration(_ raw: String?) -> String {
            guard let raw = raw?.nilIfBlank else { return "" }
            return raw.uppercased().hasPrefix("P") ? RecipeFormat.duration(raw) ?? raw : raw
        }

        /// An untouched time goes back unchanged, so saving doesn't rewrite ISO durations.
        static func storedDuration(_ text: String, original: String?) -> String {
            text == editableDuration(original) ? original ?? "" : text
        }

        /// Only what was changed. Lists go back as a whole, because Mealie rebuilds them: untouched
        /// entries exactly as they came, edited ones with their ID so links between them survive.
        func patch(from recipe: Recipe) -> RecipePatch {
            let current = Draft(recipe: recipe)
            return RecipePatch(
                name: name == current.name ? nil : name.trimmingCharacters(in: .whitespacesAndNewlines),
                description: description == current.description ? nil : description,
                recipeServings: servings == current.servings
                    ? nil : servingsNumber ?? 0,
                prepTime: prepTime == current.prepTime ? nil : Self.storedDuration(prepTime, original: recipe.prepTime),
                cookTime: cookTime == current.cookTime ? nil : Self.storedDuration(cookTime, original: recipe.cookTime),
                totalTime: totalTime == current.totalTime ? nil : Self.storedDuration(totalTime, original: recipe.totalTime),
                recipeIngredient: ingredients == current.ingredients
                    ? nil : Self.payload(ingredients, from: recipe.ingredients, before: current.ingredients) { item, text, original in
                        // Amount, unit and food no longer match the new text, so it goes back as plain text.
                        var edited = RecipeIngredient.freeText(text, title: item.title)
                        edited.referenceId = original?.referenceId
                        return edited
                    },
                recipeInstructions: steps == current.steps
                    ? nil : Self.payload(steps, from: recipe.instructions, before: current.steps) { item, text, original in
                        var edited = original ?? RecipeStep(title: item.title, text: text)
                        edited.text = text
                        return edited
                    },
                notes: notes == current.notes
                    ? nil : Self.payload(notes, from: recipe.notes ?? [], before: current.notes) { item, text, _ in
                        RecipeNote(title: item.title, text: text)
                    },
                tags: tags == current.tags ? nil : tags
            )
        }

        /// Entries emptied by the user are dropped; those that never had text (a heading) stay.
        private static func payload<Entry>(_ items: [TextItem], from originals: [Entry], before: [TextItem],
                                           edited: (TextItem, String, Entry?) -> Entry) -> [Entry] {
            items.compactMap { item in
                if let origin = item.origin, item == before[origin] { return originals[origin] }
                return item.text.nilIfBlank.map { edited(item, $0, item.origin.map { originals[$0] }) }
            }
        }
    }

    struct TextItem: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var title: String?
        /// Position in the recipe as it was loaded; nil for new entries.
        var origin: Int?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.text == rhs.text && lhs.title == rhs.title && lhs.origin == rhs.origin
        }
    }
}

// MARK: - Pieces

private struct LabeledTextField: View {
    let label: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField(placeholder, text: $text)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
        }
    }
}

/// A form section of reorderable text rows with add and delete.
private struct EditableListSection: View {
    let title: String
    let addTitle: String
    let placeholder: String
    var multiline = false
    var numbered = false
    @Binding var items: [RecipeEditorView.TextItem]

    @FocusState private var focused: UUID?

    var body: some View {
        Section {
            ForEach($items) { $item in
                HStack(alignment: .top, spacing: 10) {
                    if numbered, let index = items.firstIndex(where: { $0.id == item.id }) {
                        Text("\(index + 1).")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                    if multiline {
                        TextField(placeholder, text: $item.text, axis: .vertical)
                            .lineLimit(1...10)
                            .focused($focused, equals: item.id)
                    } else {
                        TextField(placeholder, text: $item.text)
                            .focused($focused, equals: item.id)
                    }
                }
            }
            .onDelete { items.remove(atOffsets: $0) }
            .onMove { items.move(fromOffsets: $0, toOffset: $1) }

            Button(addTitle, systemImage: "plus.circle.fill") {
                let new = RecipeEditorView.TextItem(text: "", title: nil)
                items.append(new)
                focused = new.id
            }
            .foregroundStyle(.brand)
        } header: {
            HStack {
                Text(title)
                Spacer()
                if items.count > 1 {
                    EditButton()
                        .font(.caption)
                        .textCase(nil)
                }
            }
        }
    }
}
