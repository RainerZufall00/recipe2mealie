import Testing
@testable import MealieKit

struct LocalRecipeAITests {
    /// The end of a long text used to be dropped without a word. Checked before the model is needed.
    @Test func refusesTextThatDoesNotFit() async {
        let text = String(repeating: "Kneten. ", count: 1000)
        await #expect {
            _ = try await LocalRecipeAI.extract(from: text)
        } throws: { error in
            if case LocalAIError.tooLong = error { true } else { false }
        }
    }
}
