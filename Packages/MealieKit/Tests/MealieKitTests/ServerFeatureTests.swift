import Foundation
import Testing
@testable import MealieKit

struct HTTPHeaderTests {
    @Test func acceptsHeadersAsTheyAreCopied() {
        let header = HTTPHeader(name: " CF-Access-Client-Id: ", value: "abc.access\n")
        #expect(header.isUsable)
        #expect(header.trimmed.name == "CF-Access-Client-Id")
        #expect(header.trimmed.value == "abc.access")
    }

    /// The app needs `Authorization` for the API token.
    @Test func refusesHeadersItCannotSend() {
        #expect(!HTTPHeader(name: "authorization", value: "Basic x").isUsable)
        #expect(!HTTPHeader(name: "Host", value: "example.com").isUsable)
        #expect(!HTTPHeader(name: "Two words", value: "x").isUsable)
        #expect(!HTTPHeader(name: "X-Key", value: "a\nX-Other: b").isUsable)
        #expect(!HTTPHeader(name: "X-Key", value: " ").isUsable)
        #expect(HTTPHeader(name: "X-Key").isIncomplete)
    }

    @Test func sessionSendsThem() {
        let session = URLSession.mealie(headers: [HTTPHeader(name: "X-Key", value: "secret"),
                                                  HTTPHeader(name: "Authorization", value: "no")])
        let sent = session.configuration.httpAdditionalHeaders
        #expect(sent?["X-Key"] as? String == "secret")
        #expect(sent?["Accept-Language"] != nil)
        #expect(sent?["Authorization"] == nil)
    }

    /// Images only take the detour around `AsyncImage` when they have to.
    @Test func withoutHeadersNothingChanges() {
        let url = URL(string: "https://mealie.example")!
        #expect(URLSession.mealie(headers: [HTTPHeader()]) === URLSession.mealie)
        #expect(MealieClient(serverURL: url, token: "t").imageSession == nil)
        let session = URLSession.mealie(headers: [HTTPHeader(name: "X-Key", value: "secret")])
        #expect(MealieClient(serverURL: url, token: "t", session: session).imageSession === session)
    }

    @Test func secretsStayOnTheServer() {
        let server = URL(string: "https://mealie.example/api")
        #expect(SameHostRedirects.allows(from: server, to: URL(string: "https://MEALIE.example/api/")))
        #expect(SameHostRedirects.allows(from: URL(string: "http://mealie.example"), to: server))
        #expect(!SameHostRedirects.allows(from: server, to: URL(string: "http://mealie.example/api")))
        #expect(!SameHostRedirects.allows(from: server, to: URL(string: "https://team.cloudflareaccess.com/login")))
        #expect(MealieClient.error(status: 302, body: Data()) == .redirected)
    }
}

struct ShoppingListTests {
    private func body(_ ingredients: [RecipeIngredient], scale: Double) throws -> [String: Any] {
        let data = try JSONEncoder().encode(ShoppingListAddition(recipeID: "id", ingredients: ingredients, scale: scale))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// Without the food's ID and label the item would end up as plain text outside its section.
    @Test func keepsFoodAndLabel() throws {
        let json = #"{"quantity": 200, "food": {"id": "f", "name": "Mehl", "labelId": "l", "householdsWithIngredientFood": ["zuhause"]}}"#
        let ingredient = try JSONDecoder().decode(RecipeIngredient.self, from: Data(json.utf8))
        #expect(ingredient.food?.isOnHand(in: "zuhause") == true)
        #expect(ingredient.food?.isOnHand(in: "oma") == false)
        #expect(ingredient.food?.isOnHand(in: nil) == false)

        let sent = try body([ingredient], scale: 2)
        #expect(sent["recipeId"] as? String == "id")
        #expect(sent["recipeIncrementQuantity"] as? Double == 2)
        let item = try #require((sent["recipeIngredients"] as? [[String: Any]])?.first)
        // Mealie multiplies this itself.
        #expect(item["quantity"] as? Double == 200)
        let food = try #require(item["food"] as? [String: Any])
        #expect(food["id"] as? String == "f")
        #expect(food["labelId"] as? String == "l")
    }

    /// Mealie can't scale "200 g Mehl" when it is only text.
    @Test func scalesAmountsInTheText() throws {
        let sent = try body([.freeText("200 g Mehl"), .freeText("Salz")], scale: 2)
        let items = try #require(sent["recipeIngredients"] as? [[String: Any]])
        #expect(items.map { $0["note"] as? String } == ["400 g Mehl", "Salz"])
    }
}
