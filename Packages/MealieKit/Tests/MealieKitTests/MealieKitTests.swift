import Foundation
import Testing
@testable import MealieKit

struct ServerSentEventParserTests {
    @Test func parsesMealieProgressStream() {
        var parser = ServerSentEventParser()
        let lines = [
            ": ping",
            "event: progress",
            #"data: {"message": "Video wird heruntergeladen"}"#,
            "",
            "event: progress",
            #"data: {"message": "Audio wird transkribiert"}"#,
            "event: done",
            #"data: {"slug": "one-pot-pasta"}"#
        ]
        let events = lines.compactMap { parser.consume(line: $0) }
        #expect(events == [
            .progress("Video wird heruntergeladen"),
            .progress("Audio wird transkribiert"),
            .done(slug: "one-pot-pasta")
        ])
    }

    @Test func parsesErrorEvent() {
        var parser = ServerSentEventParser()
        _ = parser.consume(line: "event: error")
        #expect(parser.consume(line: #"data: {"message": "No recipe found"}"#) == .failed("No recipe found"))
    }

    @Test func ignoresUnknownEvents() {
        var parser = ServerSentEventParser()
        _ = parser.consume(line: "event: something")
        #expect(parser.consume(line: "data: {}") == nil)
    }
}

struct FormattingTests {
    @Test func parsesIsoDurations() {
        // The unit names are localised, so assert on the numbers.
        #expect(RecipeFormat.duration("PT20M")?.contains("20") == true)
        let long = RecipeFormat.duration("PT1H30M")
        #expect(long?.contains("1") == true && long?.contains("30") == true)
    }

    @Test func normalizesSpelledOutDurations() {
        // Mealie stores whatever the source wrote, in any language.
        #expect(RecipeFormat.duration("3 hours") == RecipeFormat.duration("3 Stunden"))
        #expect(RecipeFormat.duration("25 Minuten") == RecipeFormat.duration("25 minutes"))
        #expect(RecipeFormat.duration("1 hr 30 min") == RecipeFormat.duration("PT1H30M"))
    }

    @Test func keepsUnparsableTimesAsWritten() {
        #expect(RecipeFormat.duration("über Nacht") == "über Nacht")
        #expect(RecipeFormat.duration("ca. eine Stunde") == "ca. eine Stunde")
        #expect(RecipeFormat.duration("") == nil)
        #expect(RecipeFormat.duration(nil) == nil)
    }

    @Test func editorShowsIsoTimesReadablyAndKeepsThemWhenUntouched() {
        typealias Draft = RecipeEditorView.Draft
        let shown = Draft.editableDuration("PT10M")
        #expect(shown == RecipeFormat.duration("PT10M"))
        #expect(Draft.storedDuration(shown, original: "PT10M") == "PT10M")
        #expect(Draft.storedDuration("15 min", original: "PT10M") == "15 min")
        #expect(Draft.editableDuration("über Nacht") == "über Nacht")
    }

    /// Such a value in one recipe crashed the whole recipe list.
    @Test func absurdNumbersAreShownAsWritten() {
        #expect(RecipeFormat.duration("PT99999999999999999999H") == "PT99999999999999999999H")
        #expect(RecipeFormat.duration("9000000000000000000 hours") == "9000000000000000000 hours")
        #expect(!RecipeFormat.quantity(1e30).isEmpty)
        #expect(RecipeFormat.quantity(.infinity) == "∞")
    }

    @Test func quantities() {
        #expect(RecipeFormat.quantity(0.5) == "½")
        #expect(RecipeFormat.quantity(1.5) == "1½")
        #expect(RecipeFormat.quantity(3) == "3")
        #expect(RecipeFormat.quantity(1.0 / 3) == "⅓")
    }

    @Test func ingredientWithoutQuantityIsNotScaled() {
        let ingredient = RecipeIngredient(note: "etwas Olivenöl", display: "etwas Olivenöl")
        #expect(ingredient.text(scaledBy: 2) == "etwas Olivenöl")
    }

    @Test func ingredientScalesStructuredQuantity() {
        let ingredient = RecipeIngredient(quantity: 250, unit: IngredientUnit(name: "g"),
                                          food: IngredientFood(name: "Spaghetti"), display: "250 g Spaghetti")
        #expect(ingredient.text(scaledBy: 2) == "500 g Spaghetti")
        #expect(ingredient.text() == "250 g Spaghetti")
    }

    @Test func freeTextIngredientScalesLeadingAmount() {
        func scaled(_ text: String, _ factor: Double) -> String {
            RecipeIngredient.freeText(text).text(scaledBy: factor)
        }
        #expect(scaled("4 Bananen", 0.5) == "2 Bananen")
        #expect(scaled("1/2 TL Salz", 2) == "1 TL Salz")
        #expect(scaled("1 ½ Tassen Mehl", 2) == "3 Tassen Mehl")
        #expect(scaled("1½ Tassen Mehl", 2) == "3 Tassen Mehl")
        #expect(scaled("200g Mehl", 0.75) == "150g Mehl")
        #expect(scaled("1,5 l Milch", 2) == "3 l Milch")
        #expect(scaled("1.000 g Kartoffeln", 0.5) == "500 g Kartoffeln")
        #expect(scaled("2-3 Zwiebeln", 2) == "4–6 Zwiebeln")
        #expect(scaled("- 3 Eier", 0.5) == "- 1½ Eier")
        #expect(scaled("2 Dosen (à 400 g) Tomaten", 0.5) == "1 Dosen (à 400 g) Tomaten")
        #expect(scaled("Salz und Pfeffer", 2) == "Salz und Pfeffer")
        #expect(scaled("4 Bananen", 1) == "4 Bananen")
    }

    @Test func readsEnglishThousands() {
        #expect(RecipeIngredient.freeText("1,000 g flour").text(scaledBy: 2) == "2000 g flour")
        #expect(RecipeIngredient.freeText("1,500 ml water").text(scaledBy: 2) == "3000 ml water")
        // German recipes write decimals with a comma, sometimes with three digits.
        #expect(RecipeIngredient.freeText("1,250 kg Kartoffeln").text(scaledBy: 2) == "2½ kg Kartoffeln")
        #expect(RecipeIngredient.freeText("1,500 l Wasser").text(scaledBy: 2) == "3 l Wasser")
        #expect(RecipeIngredient.freeText("0,125 l Milch").text(scaledBy: 2) == "¼ l Milch")
        #expect(RecipeIngredient.freeText("1,5 g Salz").text(scaledBy: 2) == "3 g Salz")
    }

    @Test func scaledAmountIsSeparateForHighlighting() {
        let parts = RecipeIngredient.freeText("4 Bananen").scaledText(by: 0.5)
        #expect(parts.before == "")
        #expect(parts.amount == "2")
        #expect(parts.after == " Bananen")
        #expect(RecipeIngredient.freeText("4 Bananen").scaledText(by: 1).amount == nil)
    }

    @Test func scalableAmountComesFromStructuredOrFreeText() {
        #expect(RecipeIngredient.freeText("4 Bananen").scalableAmount == 4)
        #expect(RecipeIngredient.freeText("Salz").scalableAmount == nil)
        let structured = RecipeIngredient(quantity: 250, unit: IngredientUnit(name: "g"),
                                          food: IngredientFood(name: "Spaghetti"), display: "250 g Spaghetti")
        #expect(structured.scalableAmount == 250)
    }

    @Test func readsTypedAmounts() {
        #expect(RecipeFormat.amount(from: "2") == 2)
        #expect(RecipeFormat.amount(from: "0,5") == 0.5)
        #expect(RecipeFormat.amount(from: "1½") == 1.5)
        #expect(RecipeFormat.amount(from: "3/4") == 0.75)
        #expect(RecipeFormat.amount(from: "") == nil)
        #expect(RecipeFormat.amount(from: "viel") == nil)
        #expect(RecipeFormat.amount(from: "0") == nil)
    }

    @Test func largeScaledQuantitiesAreRounded() {
        #expect(RecipeFormat.quantity(1000.0 / 3) == "333")
        #expect(RecipeFormat.quantity(12.5) == "13")
    }
}

struct OIDCTests {
    private func authorization() throws -> OIDCAuthorization {
        let json = #"{"authorization_endpoint":"https://id.example.com/authorize","client_id":"mealie","scope":"openid email profile"}"#
        let config = try JSONDecoder().decode(OIDCNativeConfig.self, from: Data(json.utf8))
        return try OIDCAuthorization(serverURL: URL(string: "https://mealie.example.com")!, config: config)
    }

    @Test func buildsAuthorizationRequestWithPKCE() throws {
        let auth = try authorization()
        let items = URLComponents(url: auth.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(auth.url.host() == "id.example.com")
        #expect(value("response_type") == "code")
        #expect(value("client_id") == "mealie")
        #expect(value("scope") == "openid email profile")
        #expect(value("redirect_uri") == OIDCAuthorization.redirectURI)
        #expect(value("state") == auth.state)
        #expect(value("nonce") == auth.nonce)
        #expect(value("code_challenge_method") == "S256")
        #expect(value("code_challenge")?.isEmpty == false)
        #expect(value("code_challenge") != auth.codeVerifier)
    }

    @Test func readsCodeOnlyWithMatchingState() throws {
        let auth = try authorization()
        let scheme = OIDCAuthorization.callbackScheme
        let good = URL(string: "\(scheme):/oauth/callback?code=abc&state=\(auth.state)")!
        #expect(try auth.code(from: good) == "abc")

        let wrongState = URL(string: "\(scheme):/oauth/callback?code=abc&state=other")!
        #expect(throws: MealieError.oidcFailed(message: nil)) { try auth.code(from: wrongState) }

        let denied = URL(string: "\(scheme):/oauth/callback?error=access_denied&error_description=Nope")!
        #expect(throws: MealieError.oidcFailed(message: "Nope")) { try auth.code(from: denied) }
    }
}

struct LinkTests {
    @Test func detectsYouTubeShorts() {
        #expect(SourceKind(url: URL(string: "https://youtube.com/shorts/abc123?si=xyz")!) == .youTubeShort)
        #expect(SourceKind(url: URL(string: "https://youtu.be/abc123")!) == .youTube)
        #expect(SourceKind(url: URL(string: "https://www.instagram.com/reel/abc/")!) == .instagram)
        #expect(SourceKind(url: URL(string: "https://www.chefkoch.de/rezepte/1")!) == .website)
    }

    @Test func removesTrackingParameters() {
        let url = URL(string: "https://youtube.com/shorts/abc123?si=tracking&feature=share")!
        #expect(url.withoutTrackingParameters.absoluteString == "https://youtube.com/shorts/abc123")
        let video = URL(string: "https://www.youtube.com/watch?v=abc&si=x")!
        #expect(video.withoutTrackingParameters.absoluteString == "https://www.youtube.com/watch?v=abc")
    }

    @Test func keepsEncodedCharactersInLinks() {
        let url = URL(string: "https://a.example/r?q=K%C3%A4se%2BSpeck&utm_source=x&t=a%26b")!
        #expect(url.withoutTrackingParameters.absoluteString == "https://a.example/r?q=K%C3%A4se%2BSpeck&t=a%26b")
        let clean = URL(string: "https://a.example/r?a=1+2&b")!
        #expect(clean.withoutTrackingParameters == clean)
    }

    @Test func findsLinkInSharedText() {
        let text = "Schau mal! https://youtube.com/shorts/abc123?si=x 😋"
        #expect(URL.firstWebLink(in: text)?.host() == "youtube.com")
        #expect(URL.firstWebLink(in: "200 g Mehl, 2 Eier") == nil)
    }

    @Test func pastedRecipeWinsOverALinkInIt() {
        let recipe = "Pfannkuchen\nZutaten\n200 g Mehl\n3 Eier\n250 ml Milch\nMehr auf https://blog.example"
        #expect(ImportSource(text: recipe) == .text(recipe))
        #expect(ImportSource(text: "Schau mal! https://youtu.be/abc?si=x")
            == .link(URL(string: "https://youtu.be/abc")!))
        #expect(ImportSource(text: "Nur Text") == .text("Nur Text"))
        #expect(ImportSource(text: "  \n") == nil)
    }

    @Test func normalizesServerAddress() {
        #expect(MealieClient.normalizedServerURL("mealie.local:9000/")?.absoluteString == "https://mealie.local:9000")
        #expect(MealieClient.normalizedServerURL("http://192.168.1.5:9925/api")?.absoluteString == "http://192.168.1.5:9925")
        #expect(MealieClient.normalizedServerURL("https://example.com/mealie/")?.absoluteString == "https://example.com/mealie")
        #expect(MealieClient.normalizedServerURL("") == nil)
        #expect(MealieClient.normalizedServerURL("ftp://example.com") == nil)
    }

    @Test func readsMealieErrorMessages() {
        #expect(MealieClient.serverMessage(in: Data(#"{"detail": "Nope"}"#.utf8)) == "Nope")
        #expect(MealieClient.serverMessage(in: Data(#"{"detail": {"message": "Kaputt"}}"#.utf8)) == "Kaputt")
        #expect(MealieClient.error(status: 401, body: Data()) == .unauthorized)
        // Signed in, but not allowed to, e.g. for a locked recipe.
        #expect(MealieClient.error(status: 403, body: Data()) == .forbidden)
    }
}

struct LocalAITests {
    @Test func readsServingsNumberWithoutGuessing() {
        #expect(LocalRecipeAI.servingsNumber(from: "4 Portionen") == 4)
        #expect(LocalRecipeAI.servingsNumber(from: "2,5 Portionen") == 2.5)
        #expect(LocalRecipeAI.servingsNumber(from: "für eine Familie") == nil)
        #expect(LocalRecipeAI.servingsNumber(from: "") == nil)
    }

    @Test func freeTextIngredientKeepsNoAmount() throws {
        let ingredient = RecipeIngredient.freeText("etwas Olivenöl")
        #expect(ingredient.quantity == nil)
        #expect(ingredient.text() == "etwas Olivenöl")

        // quantity must be written as null, otherwise Mealie shows a 0 in front of the ingredient.
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ingredient)) as? [String: Any]
        #expect(json?.keys.contains("quantity") == true)
        #expect(json?["quantity"] is NSNull)
    }
}

struct DecodingTests {
    @Test func decodesSnakeCasePagination() throws {
        // Mealie sends per_page/total_pages, unlike the rest of its API.
        let json = #"{"page": 1, "per_page": 30, "total": 42, "total_pages": 2, "items": []}"#
        let page = try JSONDecoder().decode(Page<RecipeTag>.self, from: Data(json.utf8))
        #expect(page.perPage == 30)
        #expect(page.totalPages == 2)
        #expect(page.hasMore)
    }

    @Test func decodesCamelCasePagination() throws {
        let json = #"{"page": 2, "perPage": 10, "total": 15, "totalPages": 2, "items": []}"#
        let page = try JSONDecoder().decode(Page<RecipeTag>.self, from: Data(json.utf8))
        #expect(page.perPage == 10)
        #expect(!page.hasMore)
    }

    @Test func decodesMealieRecipe() throws {
        let json = """
        {"id": "7f3c", "slug": "pasta", "name": "Pasta", "image": "abc", "recipeServings": 2,
         "totalTime": "PT20M", "orgURL": "https://youtube.com/shorts/x", "unknownField": true,
         "tags": [{"id": "1", "name": "Schnell", "slug": "schnell", "groupId": "g"}],
         "recipeIngredient": [{"quantity": null, "unit": null, "food": null, "note": "etwas Öl",
                               "display": "etwas Öl", "originalText": "some oil", "referenceId": "r"}],
         "recipeInstructions": [{"id": "s", "title": "", "summary": "", "text": "Kochen",
                                 "ingredientReferences": []}]}
        """
        let recipe = try JSONDecoder().decode(Recipe.self, from: Data(json.utf8))
        #expect(recipe.displayName == "Pasta")
        #expect(recipe.ingredients.first?.quantity == nil)
        #expect(recipe.ingredients.first?.text() == "etwas Öl")
        #expect(recipe.instructions.count == 1)
        #expect(recipe.servings == 2)
        #expect(recipe.hasImage)
    }
}

struct YouTubeTests {
    @Test func extractsVideoIDs() {
        #expect(URL(string: "https://www.youtube.com/watch?v=abc123&t=42")!.youTubeVideoID == "abc123")
        #expect(URL(string: "https://youtu.be/abc123?si=x")!.youTubeVideoID == "abc123")
        #expect(URL(string: "https://youtube.com/shorts/abc123")!.youTubeVideoID == "abc123")
        #expect(URL(string: "https://m.youtube.com/watch?v=abc123")!.youTubeVideoID == "abc123")
        #expect(URL(string: "https://www.chefkoch.de/rezepte/1")!.youTubeVideoID == nil)
    }

    @Test func parsesVideoLength() {
        #expect(YouTubeDataAPI.isoDurationSeconds("PT18M32S") == 1112)
        #expect(YouTubeDataAPI.isoDurationSeconds("PT1H2M3S") == 3723)
        #expect(YouTubeDataAPI.isoDurationSeconds("PT45S") == 45)
    }
}

struct DescriptionAnalyzerTests {
    @Test func findsRecipeLinkAndIgnoresSocialAndShops() {
        let description = """
            Heute gibt es die besten Käsespätzle!

            👉 Zum Rezept: https://www.meinblog.de/kaesespaetzle
            Mein Kochbuch: https://amzn.to/abc
            Instagram: https://instagram.com/koch
            Shop: https://shop.example.com/merch
            """
        let findings = DescriptionAnalyzer.analyze(description)
        #expect(findings.recipeLinks.map(\.absoluteString) == ["https://www.meinblog.de/kaesespaetzle"])
    }

    @Test func ignoredHostsMatchWholeNames() {
        // "x.com" is ignored, thermomix.com and pinterest-like names are not.
        let kept = "Rezept: https://www.thermomix.com/rezepte/brot"
        #expect(DescriptionAnalyzer.analyze(kept).recipeLinks == [URL(string: "https://www.thermomix.com/rezepte/brot")!])
        for host in ["x.com", "www.x.com", "www.amazon.de", "amzn.to", "de.pinterest.com", "chat.whatsapp.com"] {
            #expect(DescriptionAnalyzer.analyze("Rezept: https://\(host)/rezept").recipeLinks.isEmpty, "\(host)")
        }
    }

    @Test func linkOnLineAfterHeadingCounts() {
        let findings = DescriptionAnalyzer.analyze("Das ganze Rezept:\nhttps://example.org/p/123")
        #expect(findings.recipeLinks.count == 1)
    }

    @Test func recognisesRecipeInDescription() {
        let description = """
            Zutaten für 4 Personen:
            - 400 g Mehl
            - 4 Eier
            - 150 ml Mineralwasser
            - 1 TL Salz
            - etwas Butter

            Zubereitung: Alles verrühren und durch die Spätzlepresse drücken.
            """
        #expect(DescriptionAnalyzer.analyze(description).containsRecipe)
    }

    @Test func timestampsAndPricesAreNotIngredients() {
        let description = """
            0:00 Intro
            1:23 Der Teig
            5:40 Fazit
            20 % Rabatt mit dem Code KOCHEN
            """
        let findings = DescriptionAnalyzer.analyze(description)
        #expect(!findings.containsRecipe)
        #expect(findings.isEmpty)
    }
}

struct TikTokTests {
    @Test func recognisesRecipeWithoutLineBreaks() {
        let caption = "Die Weltbesten Zimtschnecken 😍 Rezept: 250 ml lauwarme Milch 20 g frische Hefe 60 g Zucker "
            + "1 Ei 3 EL geschmolzene Butter 1 Prise Salz 500 g Mehl #backen #zimtschnecken"
        #expect(DescriptionAnalyzer.analyze(caption).containsRecipe)
        #expect(DescriptionAnalyzer.analyze("Zutaten: ✳️800g Rindfleisch ✳️2 EL Tomatenmark ✳️1,5 l Brühe ✳️1kg Kloßteig")
            .containsRecipe)
        #expect(DescriptionAnalyzer.analyze("Zutaten: 500gr Hähnchenbrust, 2 große Kartoffeln, 1 EL Tomatenmark, "
            + "200ml Sahne, 1 EL Frischkäse").containsRecipe)
        #expect(DescriptionAnalyzer.analyze("Ihr braucht: 🌸600gr Kartoffeln 🌸1x große Zwiebel 🌸400ml Schlagsahne "
            + "🌸2 Esl. Gemüsebrühe 🌸2 Esl. Sojasauce").containsRecipe)
        #expect(!DescriptionAnalyzer.analyze("Unser Urlaub 2 Liter Wasser, 3 Gläser und 0:00 Intro").containsRecipe)
    }

    @Test func recognisesVideoLinks() {
        #expect(URL(string: "https://www.tiktok.com/@koch/video/7686878595041463585")!.isTikTokVideo)
        #expect(!URL(string: "https://vm.tiktok.com/ZTR45GpSF/")!.isTikTokVideo)
    }
}

struct InstagramTests {
    @Test func extractsShortcodes() {
        #expect(URL(string: "https://www.instagram.com/reel/DePb6WLuVae/?igsh=abc")!.instagramShortcode == "DePb6WLuVae")
        #expect(URL(string: "https://instagram.com/p/DePb6WLuVae")!.instagramShortcode == "DePb6WLuVae")
        #expect(URL(string: "https://www.instagram.com/koch/reel/Dd9RyBWBVih/")!.instagramShortcode == "Dd9RyBWBVih")
        #expect(URL(string: "https://www.instagram.com/koch/reels/")!.instagramShortcode == nil)
        #expect(URL(string: "https://www.youtube.com/p/abc")!.instagramShortcode == nil)
    }

    @Test func readsEmbedCaption() throws {
        let html = """
            <div class="Caption"><a class="CaptionUsername" href="https://www.instagram.com/koch/?utm_source=ig_embed&amp;ig_rid=x" \
            target="_blank">koch</a><br /><br />Käsespätzle &#x1f9c0;\u{2063}<br />\u{2063}<br />Zutaten:<br />400 g Mehl<br />\
            4 Eier<br />Rezept von <a href="/oma/?utm_source=ig_embed">&#064;oma</a><div class="CaptionComments">x</div></div>
            """
        let info = try #require(InstagramPost.embedCaption(in: html, code: "abc"))
        #expect(info.channel == "@koch")
        #expect(info.description == "Käsespätzle 🧀\n\nZutaten:\n400 g Mehl\n4 Eier\nRezept von @oma")
    }

    @Test func readsOpenGraphCaption() throws {
        let html = """
            <meta property="og:description" content="711K likes, 22K comments - koch on October 8, 2026: &quot;Der \
            &quot;beste&quot; Kuchen\u{2063}
            \u{2063}
            200 g Zucker&quot;. " />
            """
        let info = try #require(InstagramPost.openGraphCaption(in: html, code: "abc"))
        #expect(info.channel == "@koch")
        #expect(info.description == "Der \"beste\" Kuchen\n\n200 g Zucker")
    }

    /// What Instagram answers for posts it only shows to people with an account (issue #3).
    @Test func recognisesHiddenPosts() {
        let hidden = #"<div class="_aa4c"><div class="EmbedBrokenMedia"><div class="ebmLogo"></div></div></div>"#
        #expect(InstagramPost.isBrokenEmbed(hidden))
        #expect(InstagramPost.embedCaption(in: hidden, code: "abc") == nil)
        #expect(!InstagramPost.isBrokenEmbed(#"<div class="Embed"><div class="Caption"><div class="CaptionComments">"#))
    }

    @Test func emptyCaptionIsNoInfo() {
        #expect(InstagramPost.embedCaption(in: #"<div class="Caption"><div class="CaptionComments">"#, code: "abc") == nil)
    }
}
