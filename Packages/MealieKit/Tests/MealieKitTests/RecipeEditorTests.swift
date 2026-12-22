import Foundation
import Testing
@testable import MealieKit

struct RecipeEditorTests {
    /// Step links, sub-recipes, step summaries and extras are things the app doesn't show.
    private let json = #"""
    {"slug":"pizza","name":"Pizza","recipeYieldQuantity":12,"recipeYield":"Stück",
     "recipeIngredient":[
      {"note":"1 Prise Salz","display":"1 Prise Salz","referenceId":"r1","title":"Teig"},
      {"note":"1 Prise Salz","display":"1 Prise Salz","referenceId":"r2","title":"Belag"},
      {"quantity":1,"display":"1 Pizzateig","referenceId":"r3","referencedRecipe":{"slug":"pizzateig","id":"x"}},
      {"title":"Zum Servieren","display":"","referenceId":"r4"}],
     "recipeInstructions":[
      {"id":"s1","title":"","summary":"Kurz","text":"Kneten","ingredientReferences":[{"referenceId":"r1"}]},
      {"id":"s2","title":"","summary":"","text":"Backen","ingredientReferences":[{"referenceId":"r3"}]}],
     "notes":[{"title":"Tipp","text":"Heiß backen"}]}
    """#

    private func recipe() throws -> Recipe { try JSONDecoder().decode(Recipe.self, from: Data(json.utf8)) }

    private func body(_ patch: RecipePatch) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(patch)) as? [String: Any])
    }

    @Test func onlyTheChangedFieldIsSent() throws {
        var draft = RecipeEditorView.Draft(recipe: try recipe())
        draft.name = "Pizza Margherita"
        let sent = try body(draft.patch(from: recipe()))
        #expect(Set(sent.keys) == ["name"])
    }

    @Test func unreadableServingsAreNotSavedAsZero() throws {
        var draft = RecipeEditorView.Draft(recipe: try recipe())
        #expect(!draft.hasUnreadableServings(comparedTo: try recipe()))
        draft.servings = "4-6"
        #expect(draft.hasUnreadableServings(comparedTo: try recipe()))
        draft.servings = " 4,5 "
        #expect(!draft.hasUnreadableServings(comparedTo: try recipe()))
        #expect(draft.patch(from: try recipe()).recipeServings == 4.5)
        draft.servings = ""
        #expect(!draft.hasUnreadableServings(comparedTo: try recipe()))
        #expect(draft.patch(from: try recipe()).recipeServings == 0)
    }

    @Test func editingAStepKeepsItsLinksAndTheOtherSteps() throws {
        var draft = RecipeEditorView.Draft(recipe: try recipe())
        draft.steps[1].text = "Backen bei 250 °C"
        let sent = try body(draft.patch(from: recipe()))
        #expect(Set(sent.keys) == ["recipeInstructions"])
        let steps = try #require(sent["recipeInstructions"] as? [[String: Any]])
        #expect(steps.map { $0["id"] as? String } == ["s1", "s2"])
        #expect(steps[0]["summary"] as? String == "Kurz")
        #expect(steps.allSatisfy { ($0["ingredientReferences"] as? [[String: Any]])?.count == 1 })
        #expect(steps[1]["text"] as? String == "Backen bei 250 °C")
    }

    @Test func editingAnIngredientKeepsTheOthers() throws {
        var draft = RecipeEditorView.Draft(recipe: try recipe())
        draft.ingredients[0].text = "2 Prisen Salz"
        draft.ingredients.append(.init(text: "Basilikum", title: nil))
        let sent = try body(draft.patch(from: recipe()))
        let ingredients = try #require(sent["recipeIngredient"] as? [[String: Any]])
        #expect(ingredients.map { $0["referenceId"] as? String } == ["r1", "r2", "r3", "r4", nil])
        #expect(ingredients[0]["note"] as? String == "2 Prisen Salz")
        #expect((ingredients[2]["referencedRecipe"] as? [String: Any])?["slug"] as? String == "pizzateig")
        #expect(ingredients[3]["title"] as? String == "Zum Servieren")
    }

    @Test func removingAndReorderingWorks() throws {
        var draft = RecipeEditorView.Draft(recipe: try recipe())
        draft.ingredients.remove(at: 0)
        draft.ingredients.swapAt(0, 1)
        draft.notes = []
        let sent = try body(draft.patch(from: recipe()))
        #expect((sent["recipeIngredient"] as? [[String: Any]])?.map { $0["referenceId"] as? String } == ["r3", "r2", "r4"])
        #expect((sent["notes"] as? [Any])?.isEmpty == true)
    }

    @Test func swappingEqualLinesIsAChange() throws {
        let original = try recipe()
        var draft = RecipeEditorView.Draft(recipe: original)
        #expect(!draft.hasChanges(from: original))
        draft.steps.swapAt(0, 1)
        #expect(draft.hasChanges(from: original))
    }

    /// Mealie's answer to a small change can leave out ingredients and steps.
    @Test func detailsSurviveAShortAnswer() throws {
        let original = try recipe()
        let merged = Recipe(recipeID: nil, slug: "pizza-margherita", name: "Pizza Margherita").keepingDetails(of: original)
        #expect(merged.slug == "pizza-margherita")
        #expect(merged.ingredients.count == 4 && merged.instructions.count == 2 && merged.notes?.count == 1)
    }
}
