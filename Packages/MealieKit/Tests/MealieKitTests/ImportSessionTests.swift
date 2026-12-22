import Foundation
import Testing
@testable import MealieKit

/// Mealie stand-in that records what the app asks for.
final class FakeMealie: MealieAPI, @unchecked Sendable {
    let serverURL = URL(string: "https://mealie.example")!
    /// Slugs that exist on the "server".
    var recipes: [String] = []
    var patches: [RecipePatch] = []
    var updateError: (any Error)?
    /// Mealie renames a recipe whose name is taken, and refuses to rename it back.
    var takenNames: Set<String> = []

    func createRecipe(name: String) async throws -> String {
        recipes.append(takenNames.contains(name) ? "\(name)-1" : name)
        return recipes.last!
    }

    func updateRecipe(slug: String, changes: RecipePatch) async throws -> Recipe {
        patches.append(changes)
        if let updateError { throw updateError }
        if let name = changes.name, takenNames.contains(name) {
            throw MealieError.server(status: 400, message: "Recipe already exists")
        }
        return Recipe(recipeID: nil, slug: slug, name: slug)
    }

    func deleteRecipe(slug: String) async throws { recipes.removeAll { $0 == slug } }
    func recipe(slug: String) async throws -> Recipe { Recipe(recipeID: nil, slug: slug, name: slug) }
    func currentUser() async throws -> MealieUser { MealieUser() }
    func recipes(page: Int, perPage: Int, search: String?, tagSlugs: [String]) async throws -> Page<RecipeSummary> {
        Page(page: 1, perPage: perPage, total: 0, totalPages: 1, items: [])
    }
    func uploadImage(slug: String, jpeg: Data) async throws -> String { "" }
    func probeRecipe(at url: URL) async throws -> String? { nil }
    func allTags() async throws -> [RecipeTag] { [] }
    func createTag(name: String) async throws -> RecipeTag { RecipeTag(id: nil, name: name, slug: name) }
    func importRecipe(from source: ImportSource, options: ImportOptions) -> AsyncThrowingStream<ImportEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

struct LocalSaveTests {
    private var draft: Recipe {
        var recipe = Recipe(recipeID: nil, slug: "", name: "Pfannkuchen")
        recipe.recipeIngredient = [.freeText("3 Eier")]
        return recipe
    }

    @Test func savesRecipeWhoseNameIsTaken() async throws {
        let api = FakeMealie()
        api.takenNames = ["Pfannkuchen"]
        let saved = try await ImportSession.save(draft, link: "https://video.example", with: api)
        #expect(saved.slug == "Pfannkuchen-1")
        #expect(api.patches.first?.recipeIngredient?.count == 1)
        #expect(api.patches.first?.orgURL == "https://video.example")
    }

    @Test func leavesNoEmptyRecipeBehindWhenSavingFails() async {
        let api = FakeMealie()
        api.updateError = URLError(.networkConnectionLost)
        await #expect(throws: URLError.self) { try await ImportSession.save(draft, link: nil, with: api) }
        #expect(api.recipes.isEmpty)
    }
}

@Suite(.serialized)
struct ImportHistoryTests {
    /// Mealie derives the slug from the name, so renaming a recipe moves it.
    @Test func entryFollowsARenamedRecipe() {
        let previous = ImportHistory.load()
        defer {
            ImportHistory.clear()
            previous.reversed().forEach(ImportHistory.add)
        }
        ImportHistory.clear()
        for slug in ["suppe", "pfannkuchen"] {
            ImportHistory.add(ImportRecord(slug: slug, name: slug, sourceTitle: "Text", date: .now))
        }
        var renamed = Recipe(recipeID: "id", slug: "eierkuchen", name: "Eierkuchen")
        renamed.image = "neu"
        ImportHistory.update(slug: "pfannkuchen", with: renamed)
        #expect(ImportHistory.load().map(\.slug) == ["eierkuchen", "suppe"])
        #expect(ImportHistory.load().first?.name == "Eierkuchen")
        #expect(ImportHistory.load().first?.imageKey == "neu")

        ImportHistory.update(slug: "unbekannt", with: renamed)
        #expect(ImportHistory.load().count == 2)
    }
}
