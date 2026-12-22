import SwiftUI

/// Puts a recipe's ingredients on a Mealie shopping list, like "Add to List" in Mealie's web UI.
struct ShoppingListSheet: View {
    let recipe: Recipe
    let recipeID: String
    let api: any MealieAPI
    /// How much of the recipe to buy for; 1 is as written.
    let scale: Double
    /// Called with the list's name once Mealie has saved the ingredients.
    let onAdded: (String) -> Void

    @State private var lists: [ShoppingList]?
    @AppStorage("shoppingListID", store: AppGroup.defaults) private var listID = ""
    @State private var newListName = L("Einkaufsliste")
    @State private var selected: Set<Int> = []
    @State private var onHand: Set<Int> = []
    @State private var loadError: String?
    @State private var isSaving = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let lists {
                    form(lists)
                } else if let loadError {
                    ContentUnavailableView(L("Einkaufslisten nicht verfügbar"), systemImage: "exclamationmark.triangle",
                                           description: Text(loadError))
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(L("Zur Einkaufsliste"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Abbrechen"), systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Hinzufügen"), systemImage: "checkmark") { Task { await add() } }
                        .disabled(isSaving || selected.isEmpty || lists == nil
                                  || (lists?.isEmpty == true && newListName.nilIfBlank == nil))
                }
            }
            .task { await load() }
            .alert(L("Das hat nicht geklappt"), isPresented: .constant(error != nil)) {
                Button(L("OK")) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    private func form(_ lists: [ShoppingList]) -> some View {
        Form {
            Section {
                if lists.isEmpty {
                    TextField(L("Name der neuen Liste"), text: $newListName)
                } else {
                    Picker(L("Liste"), selection: $listID) {
                        ForEach(lists) { Text($0.displayName).tag($0.id) }
                    }
                }
            } footer: {
                if lists.isEmpty { Text(L("In Mealie gibt es noch keine Einkaufsliste. Die App legt diese an.")) }
            }

            Section {
                ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { index, ingredient in
                    if let title = ingredient.title?.nilIfBlank {
                        Text(title).font(.headline)
                    }
                    if !ingredient.isSectionHeader { row(index, ingredient) }
                }
            } header: {
                HStack {
                    Text(L("Zutaten"))
                    Spacer()
                    Button(selected.isEmpty ? L("Alle auswählen") : L("Auswahl aufheben")) {
                        selected = selected.isEmpty ? Set(items) : []
                    }
                    .font(.footnote)
                }
            }
        }
    }

    private func row(_ index: Int, _ ingredient: RecipeIngredient) -> some View {
        let isSelected = selected.contains(index)
        return Button {
            selected.formSymmetricDifference([index])
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.brand : Color.secondary)
                Text(ingredient.text(scaledBy: scale))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if onHand.contains(index) {
                    Text(L("Vorrätig")).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var items: [Int] {
        recipe.ingredients.indices.filter { !recipe.ingredients[$0].isSectionHeader }
    }

    private func load() async {
        async let user = api.currentUser()
        do {
            let loaded = try await api.shoppingLists()
            // Without the household nothing counts as on hand; the list still works.
            let household = (try? await user)?.householdSlug
            onHand = Set(items.filter { recipe.ingredients[$0].food?.isOnHand(in: household) == true })
            selected = Set(items).subtracting(onHand)
            if !loaded.contains(where: { $0.id == listID }) { listID = loaded.first?.id ?? "" }
            lists = loaded
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func add() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let list: ShoppingList
            if let chosen = lists?.first(where: { $0.id == listID }) {
                list = chosen
            } else {
                list = try await api.createShoppingList(name: newListName)
                // Trying again after an error must not create a second one.
                lists = [list]
                listID = list.id
            }
            let ingredients = selected.sorted().map { recipe.ingredients[$0] }
            try await api.addToShoppingList(id: list.id, ShoppingListAddition(recipeID: recipeID, ingredients: ingredients,
                                                                             scale: scale))
            onAdded(list.displayName)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
