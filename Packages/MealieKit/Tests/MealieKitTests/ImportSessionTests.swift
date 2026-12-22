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
    /// How often loading a recipe fails before it works.
    var failingLoads = 0
    var imports = 0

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
    func recipe(slug: String) async throws -> Recipe {
        guard failingLoads == 0 else {
            failingLoads -= 1
            throw URLError(.networkConnectionLost)
        }
        return Recipe(recipeID: nil, slug: slug, name: slug)
    }
    func currentUser() async throws -> MealieUser { MealieUser() }
    func recipes(page: Int, perPage: Int, search: String?, tagSlugs: [String]) async throws -> Page<RecipeSummary> {
        Page(page: 1, perPage: perPage, total: 0, totalPages: 1, items: [])
    }
    func uploadImage(slug: String, jpeg: Data) async throws -> String { "" }
    func probeRecipe(at url: URL) async throws -> String? { nil }
    func allTags() async throws -> [RecipeTag] { [] }
    func createTag(name: String) async throws -> RecipeTag { RecipeTag(id: nil, name: name, slug: name) }
    func shoppingLists() async throws -> [ShoppingList] { [] }
    func createShoppingList(name: String) async throws -> ShoppingList { ShoppingList(id: name, name: name) }
    func addToShoppingList(id: String, _ addition: ShoppingListAddition) async throws {}
    func importRecipe(from source: ImportSource, options: ImportOptions) -> AsyncThrowingStream<ImportEvent, Error> {
        imports += 1
        return AsyncThrowingStream {
            $0.yield(.done(slug: "suppe"))
            $0.finish()
        }
    }
}

@MainActor
struct ServerImportTests {
    private let link = ImportSource.link(URL(string: "https://recipes.example/suppe")!)

    private func finished(_ session: ImportSession) async {
        for _ in 0..<500 where session.isRunning { try? await Task.sleep(for: .milliseconds(10)) }
    }

    /// Once Mealie has saved the recipe, "try again" must not import it a second time.
    @Test func retryAfterSavingOnlyLoadsTheRecipe() async {
        let api = FakeMealie()
        api.failingLoads = 1
        let session = ImportSession(source: link, api: api)
        session.start(options: ImportOptions())
        await finished(session)
        guard case .failed = session.phase else { return #expect(session.phase == .failed("")) }
        #expect(session.isSavedInMealie)
        #expect(session.descriptionFallback == nil)

        session.retry(options: ImportOptions())
        await finished(session)
        #expect(session.importedRecipe?.slug == "suppe")
        #expect(api.imports == 1)
        ImportHistory.remove(slug: "suppe")
    }

    /// Only Mealie AI can translate. The switch applies to a video's description, too.
    @Test func translatingADescriptionNeedsMealieAI() {
        let session = ImportSession(source: link, api: FakeMealie())
        let description = ImportSource.text("200 g Mehl")
        let plain = ImportOptions(translateLanguage: nil)
        let translated = ImportOptions(translateLanguage: "German")
        #expect(!session.usesLocalAI(for: description, with: translated))
        #expect(session.usesLocalAI(for: description, with: plain) == LocalRecipeAI.availability.isAvailable)
        // Pasted text stays on the device; there the switch is disabled.
        let pasted = ImportSession(source: description, api: FakeMealie())
        #expect(pasted.usesLocalAI(with: translated) == LocalRecipeAI.availability.isAvailable)
    }

    /// The link back to the video is a bonus; the recipe is there without it.
    @Test func importSucceedsWhenOnlyTheSourceLinkFails() async {
        let api = FakeMealie()
        api.updateError = URLError(.networkConnectionLost)
        let session = ImportSession(source: link, api: api)
        session.start(options: ImportOptions(preferLocalAI: false), using: .text("200 g Mehl"))
        await finished(session)
        #expect(session.importedRecipe?.slug == "suppe")
        #expect(api.patches.first?.orgURL == "https://recipes.example/suppe")
        ImportHistory.remove(slug: "suppe")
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
