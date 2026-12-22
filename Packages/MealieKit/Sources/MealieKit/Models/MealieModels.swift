import Foundation

// DTOs for the Mealie REST API (v3.x). Fields are optional wherever Mealie may omit them,
// so newer or older servers don't break decoding.

public struct RecipeSummary: Codable, Hashable, Identifiable, Sendable {
    /// Mealie's UUID, needed for image URLs. Identity is the slug, which is always present.
    public var recipeID: String?
    public var slug: String
    public var name: String?
    public var description: String?
    public var image: String?
    public var totalTime: String?
    public var prepTime: String?
    public var cookTime: String?
    public var performTime: String?
    public var recipeServings: Double?
    public var recipeYield: String?
    public var tags: [RecipeTag]?
    public var recipeCategory: [RecipeCategory]?
    public var rating: Double?
    public var orgURL: String?
    public var dateAdded: String?

    public var id: String { slug }
    public var displayName: String { name?.nilIfBlank ?? slug }
    public var hasImage: Bool { image != nil && recipeID != nil }

    enum CodingKeys: String, CodingKey {
        case recipeID = "id"
        case slug, name, description, image, totalTime, prepTime, cookTime, performTime
        case recipeServings, recipeYield, tags, recipeCategory, rating, orgURL, dateAdded
    }
}

public struct Recipe: Codable, Hashable, Identifiable, Sendable {
    public var recipeID: String?
    public var slug: String
    public var name: String?
    public var description: String?
    public var image: String?
    public var totalTime: String?
    public var prepTime: String?
    public var cookTime: String?
    public var performTime: String?
    public var recipeServings: Double?
    public var recipeYieldQuantity: Double?
    public var recipeYield: String?
    public var tags: [RecipeTag]?
    public var recipeCategory: [RecipeCategory]?
    public var rating: Double?
    public var orgURL: String?
    public var recipeIngredient: [RecipeIngredient]?
    public var recipeInstructions: [RecipeStep]?
    public var notes: [RecipeNote]?

    public var id: String { slug }
    public var displayName: String { name?.nilIfBlank ?? slug }
    public var ingredients: [RecipeIngredient] { recipeIngredient ?? [] }
    public var instructions: [RecipeStep] { recipeInstructions ?? [] }
    public var hasImage: Bool { image != nil && recipeID != nil }
    public var sourceURL: URL? { orgURL.flatMap { URL(string: $0) } }

    enum CodingKeys: String, CodingKey {
        case recipeID = "id"
        case slug, name, description, image, totalTime, prepTime, cookTime, performTime
        case recipeServings, recipeYieldQuantity, recipeYield, tags, recipeCategory, rating, orgURL
        case recipeIngredient, recipeInstructions, notes
    }

    /// Servings as a number, falling back to Mealie's yield quantity.
    public var servings: Double? {
        if let recipeServings, recipeServings > 0 { return recipeServings }
        if let recipeYieldQuantity, recipeYieldQuantity > 0 { return recipeYieldQuantity }
        return nil
    }

    /// Mealie's answer to a small change can leave out nested data; keep what we already have.
    func keepingDetails(of previous: Recipe) -> Recipe {
        var copy = self
        copy.recipeIngredient = recipeIngredient ?? previous.recipeIngredient
        copy.recipeInstructions = recipeInstructions ?? previous.recipeInstructions
        copy.notes = notes ?? previous.notes
        copy.tags = tags ?? previous.tags
        return copy
    }
}

/// Any JSON, to hand fields the app doesn't know back to Mealie unchanged.
public enum JSONValue: Codable, Hashable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([JSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// The fields of a JSON object that `Known` doesn't cover.
    static func unknownFields<Known: CodingKey>(in decoder: any Decoder, besides known: Known.Type) throws -> [String: JSONValue] {
        try [String: JSONValue](from: decoder).filter { Known(stringValue: $0.key) == nil }
    }
}

public struct RecipeTag: Codable, Hashable, Identifiable, Sendable {
    public var id: String?
    public var name: String
    public var slug: String

    public init(id: String?, name: String, slug: String) {
        self.id = id
        self.name = name
        self.slug = slug
    }
}

public struct RecipeCategory: Codable, Hashable, Identifiable, Sendable {
    public var id: String?
    public var name: String
    public var slug: String
}

public struct RecipeIngredient: Codable, Hashable, Sendable {
    public var referenceId: String?
    public var title: String?
    public var quantity: Double?
    public var unit: IngredientUnit?
    public var food: IngredientFood?
    public var note: String?
    public var display: String?
    public var originalText: String?
    /// Everything else Mealie sent, like a recipe used as an ingredient.
    var other: [String: JSONValue] = [:]

    public init(referenceId: String? = nil, title: String? = nil, quantity: Double? = nil,
                unit: IngredientUnit? = nil, food: IngredientFood? = nil, note: String? = nil,
                display: String? = nil, originalText: String? = nil) {
        self.referenceId = referenceId
        self.title = title
        self.quantity = quantity
        self.unit = unit
        self.food = food
        self.note = note
        self.display = display
        self.originalText = originalText
    }

    /// An ingredient the user typed. Mealie builds `display` from `note` when it is empty.
    public static func freeText(_ text: String, title: String? = nil) -> RecipeIngredient {
        RecipeIngredient(title: title, note: text, display: "", originalText: text)
    }

    enum CodingKeys: String, CodingKey {
        case referenceId, title, quantity, unit, food, note, display, originalText
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        referenceId = try container.decodeIfPresent(String.self, forKey: .referenceId)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        quantity = try container.decodeIfPresent(Double.self, forKey: .quantity)
        unit = try container.decodeIfPresent(IngredientUnit.self, forKey: .unit)
        food = try container.decodeIfPresent(IngredientFood.self, forKey: .food)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        display = try container.decodeIfPresent(String.self, forKey: .display)
        originalText = try container.decodeIfPresent(String.self, forKey: .originalText)
        other = try JSONValue.unknownFields(in: decoder, besides: CodingKeys.self)
    }

    /// `quantity` is written even when nil: leaving it out makes Mealie fall back to 0,
    /// which would show "0" in front of ingredients that never had an amount.
    public func encode(to encoder: any Encoder) throws {
        try other.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(quantity, forKey: .quantity)
        try container.encodeIfPresent(referenceId, forKey: .referenceId)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(unit, forKey: .unit)
        try container.encodeIfPresent(food, forKey: .food)
        try container.encodeIfPresent(note, forKey: .note)
        try container.encodeIfPresent(display, forKey: .display)
        try container.encodeIfPresent(originalText, forKey: .originalText)
    }
}

/// Fields to change on an existing recipe. Everything left nil stays untouched.
public struct RecipePatch: Encodable, Sendable {
    public var name: String?
    public var description: String?
    public var recipeServings: Double?
    public var prepTime: String?
    public var cookTime: String?
    public var totalTime: String?
    public var recipeIngredient: [RecipeIngredient]?
    public var recipeInstructions: [RecipeStep]?
    public var notes: [RecipeNote]?
    public var tags: [RecipeTag]?
    public var orgURL: String?

    public init(name: String? = nil, description: String? = nil, recipeServings: Double? = nil,
                prepTime: String? = nil, cookTime: String? = nil, totalTime: String? = nil,
                recipeIngredient: [RecipeIngredient]? = nil, recipeInstructions: [RecipeStep]? = nil,
                notes: [RecipeNote]? = nil, tags: [RecipeTag]? = nil, orgURL: String? = nil) {
        self.name = name
        self.description = description
        self.recipeServings = recipeServings
        self.prepTime = prepTime
        self.cookTime = cookTime
        self.totalTime = totalTime
        self.recipeIngredient = recipeIngredient
        self.recipeInstructions = recipeInstructions
        self.notes = notes
        self.tags = tags
        self.orgURL = orgURL
    }
}

public struct IngredientUnit: Codable, Hashable, Sendable {
    public var id: String?
    public var name: String
    public var pluralName: String?
    public var abbreviation: String?
    public var useAbbreviation: Bool?
    public var fraction: Bool?
}

public struct IngredientFood: Codable, Hashable, Sendable {
    public var id: String?
    public var name: String
    public var pluralName: String?
    /// The shopping list section the food belongs to.
    public var labelId: String?
    /// Slugs of the households that marked the food as "on hand".
    public var householdsWithIngredientFood: [String]?

    public func isOnHand(in household: String?) -> Bool {
        guard let household else { return false }
        return householdsWithIngredientFood?.contains(household) == true
    }
}

public struct ShoppingList: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String?

    public var displayName: String { name?.nilIfBlank ?? L("Einkaufsliste") }
}

/// Ingredients of one recipe for a shopping list, as Mealie's web UI sends them.
public struct ShoppingListAddition: Encodable, Sendable {
    var recipeId: String
    var recipeIncrementQuantity: Double
    var recipeIngredients: [RecipeIngredient]

    public init(recipeID: String, ingredients: [RecipeIngredient], scale: Double) {
        recipeId = recipeID
        recipeIncrementQuantity = scale
        recipeIngredients = ingredients.map { ingredient in
            // Mealie multiplies `quantity`, but can't scale an amount that is only part of the text.
            guard (ingredient.quantity ?? 0) == 0, ingredient.unit == nil, ingredient.food == nil else { return ingredient }
            var ingredient = ingredient
            ingredient.note = ingredient.text(scaledBy: scale)
            return ingredient
        }
    }
}

public struct RecipeStep: Codable, Hashable, Sendable {
    public var id: String?
    public var title: String?
    public var summary: String?
    public var text: String
    /// Everything else Mealie sent, like the ingredients linked to this step.
    var other: [String: JSONValue] = [:]

    enum CodingKeys: String, CodingKey { case id, title, summary, text }
}

extension RecipeStep {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        text = try container.decode(String.self, forKey: .text)
        other = try JSONValue.unknownFields(in: decoder, besides: CodingKeys.self)
    }

    public func encode(to encoder: any Encoder) throws {
        try other.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(summary, forKey: .summary)
        try container.encode(text, forKey: .text)
    }
}

public struct RecipeNote: Codable, Hashable, Sendable {
    public var title: String?
    public var text: String?
}

/// Mealie's pagination envelope. It uses snake_case (`per_page`) unlike the rest of the API,
/// and older versions differ, so both spellings are accepted and counts are optional.
public struct Page<Item: Codable & Sendable>: Codable, Sendable {
    public var page: Int
    public var perPage: Int
    public var total: Int
    public var totalPages: Int
    public var items: [Item]

    public var hasMore: Bool { page < totalPages }

    enum CodingKeys: String, CodingKey {
        case page, total, items
        case perPage, per_page
        case totalPages, total_pages
    }

    public init(page: Int, perPage: Int, total: Int, totalPages: Int, items: [Item]) {
        self.page = page
        self.perPage = perPage
        self.total = total
        self.totalPages = totalPages
        self.items = items
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([Item].self, forKey: .items) ?? []
        page = try container.decodeIfPresent(Int.self, forKey: .page) ?? 1
        total = try container.decodeIfPresent(Int.self, forKey: .total) ?? items.count
        perPage = try container.decodeIfPresent(Int.self, forKey: .perPage)
            ?? container.decodeIfPresent(Int.self, forKey: .per_page)
            ?? items.count
        totalPages = try container.decodeIfPresent(Int.self, forKey: .totalPages)
            ?? container.decodeIfPresent(Int.self, forKey: .total_pages)
            ?? 1
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(page, forKey: .page)
        try container.encode(perPage, forKey: .perPage)
        try container.encode(total, forKey: .total)
        try container.encode(totalPages, forKey: .totalPages)
        try container.encode(items, forKey: .items)
    }
}

public struct MealieUser: Codable, Hashable, Sendable {
    public var id: String?
    public var username: String?
    public var fullName: String?
    public var email: String?
    public var groupSlug: String?
    public var household: String?
    public var householdSlug: String?

    public var displayName: String { fullName?.nilIfBlank ?? username ?? email ?? "Mealie" }
}

public struct MealieAppInfo: Codable, Sendable {
    public var version: String
    public var allowPasswordLogin: Bool?
    public var enableOidc: Bool?
    public var oidcProviderName: String?
}

struct AuthTokenResponse: Codable {
    var accessToken: String

    enum CodingKeys: String, CodingKey { case accessToken = "access_token" }
}

struct APITokenResponse: Codable {
    var token: String
}

extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
