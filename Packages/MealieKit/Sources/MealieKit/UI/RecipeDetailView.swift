import SwiftUI

/// Keeps the display on while cooking. Only the app provides this; extensions can't control it.
public struct KeepScreenAwakeAction: Equatable {
    private let handler: @MainActor (Bool) -> Void

    public init(_ handler: @escaping @MainActor (Bool) -> Void) { self.handler = handler }

    @MainActor public func callAsFunction(_ enabled: Bool) { handler(enabled) }

    // The action never changes during the app's lifetime.
    public static func == (lhs: Self, rhs: Self) -> Bool { true }
}

extension EnvironmentValues {
    @Entry public var keepScreenAwake: KeepScreenAwakeAction? = nil
}

public struct RecipeDetailView: View {
    let slug: String
    let api: any MealieAPI
    private let initialWebURL: URL?
    /// Called with the slug so far and the recipe after every change, because a new name gives
    /// the recipe a new slug.
    let onUpdated: (@MainActor (String, Recipe) -> Void)?
    /// Offers deleting the recipe; called with its slug once Mealie has deleted it.
    let onDeleted: (@MainActor (String) -> Void)?

    @State private var recipe: Recipe?
    @State private var loadError: String?
    /// How much of the recipe to show; 1 is as written.
    @State private var scale = 1.0
    @State private var amountPrompt: AmountPrompt?
    @State private var amountInput = ""
    @State private var checkedIngredients: Set<Int> = []
    @State private var doneSteps: Set<Int> = []
    @State private var cookMode = false
    @State private var notice: Notice?
    @State private var editing = false
    @State private var addingToShoppingList = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.keepScreenAwake) private var keepScreenAwake
    @Environment(\.horizontalSizeClass) private var sizeClass

    public init(slug: String, api: any MealieAPI, initial: Recipe? = nil, webURL: URL? = nil,
                onUpdated: (@MainActor (String, Recipe) -> Void)? = nil,
                onDeleted: (@MainActor (String) -> Void)? = nil) {
        self.slug = slug
        self.api = api
        self.initialWebURL = webURL
        self.onUpdated = onUpdated
        self.onDeleted = onDeleted
        _recipe = State(initialValue: initial)
    }

    /// Shown at the top for a moment.
    private struct Notice: Equatable {
        let text: String
        let symbol: String
    }

    /// Where the recipe lives now, also after it was renamed here.
    private var currentSlug: String { recipe?.slug ?? slug }

    private var webURL: URL? {
        guard let initialWebURL, initialWebURL.lastPathComponent == slug else { return initialWebURL }
        return initialWebURL.deletingLastPathComponent().appending(path: currentSlug)
    }

    private func update(_ changed: Recipe) {
        let previousSlug = currentSlug
        recipe = changed
        ImportHistory.update(slug: previousSlug, with: changed)
        onUpdated?(previousSlug, changed)
    }

    public var body: some View {
        Group {
            if let recipe {
                content(recipe)
            } else if let loadError {
                ContentUnavailableView(L("Rezept nicht verfügbar"), systemImage: "exclamationmark.triangle",
                                       description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(recipe?.displayName ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task(id: slug) { await load() }
        .onDisappear { if cookMode { keepScreenAwake?(false) } }
        .overlay(alignment: .top) {
            if let notice {
                Label(notice.text, systemImage: notice.symbol)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation { notice = nil }
        }
        .sheet(isPresented: $editing) {
            if let recipe {
                RecipeEditorView(recipe: recipe, api: api, onDelete: onDeleted.map { onDeleted in
                    {
                        let slug = currentSlug
                        try await api.deleteRecipe(slug: slug)
                        ImportHistory.remove(slug: slug)
                        onDeleted(slug)
                        dismiss()
                    }
                }) { saved in
                    update(saved)
                    scale = 1
                    checkedIngredients = []
                    doneSteps = []
                }
                // A long form; on iPad the default form sheet cuts most of it off.
                .presentationSizing(.page)
            }
        }
    }

    // MARK: Content

    private func content(_ recipe: Recipe) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(recipe)

                columnLayout {
                    ingredients(recipe).frame(maxWidth: sizeClass == .regular ? 360 : nil)
                    instructions(recipe)
                }

                notes(recipe)
                links(recipe)
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await load() }
    }

    /// Folding an iPhone Duo changes the size class mid-recipe; one layout keeps the views in place.
    private var columnLayout: AnyLayout {
        sizeClass == .regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                              : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
    }

    private func header(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            RecipeImage(url: api.imageURL(for: recipe, size: .original), session: api.imageSession, cornerRadius: 28)
                .frame(height: recipe.hasImage ? (sizeClass == .regular ? 380 : 260) : 160)
                .overlay(alignment: .bottomTrailing) {
                    CoverImageMenu(recipe: recipe, api: api, onUpdated: { update($0) }) {
                        CoverImageButtonLabel(hasImage: recipe.hasImage)
                    }
                    .padding(14)
                }

            Text(recipe.displayName)
                .font(.largeTitle.bold())
                .fontDesign(.serif)

            if let description = recipe.description?.nilIfBlank {
                Text(description)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            FlowLayout {
                if let time = RecipeFormat.duration(recipe.prepTime) {
                    InfoChip(L("Vorb. \(time)"), systemImage: "timer")
                }
                if let time = RecipeFormat.duration(recipe.cookTime ?? recipe.performTime) {
                    InfoChip(L("Kochen \(time)"), systemImage: "flame")
                }
                if let time = RecipeFormat.duration(recipe.totalTime) {
                    InfoChip(L("Gesamt \(time)"), systemImage: "clock")
                }
                if let yield = recipe.recipeYield?.nilIfBlank, recipe.servings == nil {
                    InfoChip(yield, systemImage: "person.2")
                }
                ForEach(recipe.tags ?? []) { tag in
                    InfoChip(L("#\(tag.name)"))
                }
            }
        }
    }

    /// "I have 2 bananas": scales the recipe to the amount the user has of one ingredient.
    private struct AmountPrompt: Identifiable {
        let id: Int
        let ingredient: String
        let amount: Double
    }

    private func ingredients(_ recipe: Recipe) -> some View {
        let canScale = recipe.ingredients.contains { $0.scalableAmount != nil }

        return VStack(alignment: .leading, spacing: 12) {
            // The column can be narrow on the inner display of an iPhone Duo.
            ViewThatFits(in: .horizontal) {
                HStack {
                    SectionTitle(L("Zutaten"))
                    Spacer()
                    scaleControls(servings: recipe.servings, canScale: canScale)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(L("Zutaten"))
                    HStack { scaleControls(servings: recipe.servings, canScale: canScale) }
                }
            }

            if recipe.ingredients.isEmpty {
                Text(L("Keine Zutaten erkannt.")).foregroundStyle(.secondary)
            }

            ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { index, ingredient in
                if let title = ingredient.title?.nilIfBlank {
                    Text(title)
                        .font(.headline)
                        .padding(.top, index == 0 ? 0 : 8)
                }
                if !ingredient.isSectionHeader {
                    let checked = checkedIngredients.contains(index)
                    Button {
                        checkedIngredients.formSymmetricDifference([index])
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(checked ? Color.brand : Color.secondary)
                            Text(ingredientLine(ingredient, highlighted: !checked))
                                .strikethrough(checked)
                                .foregroundStyle(checked ? .secondary : .primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: checked)
                    .contextMenu {
                        if let amount = ingredient.scalableAmount {
                            Button(L("Ich habe …"), systemImage: "scalemass") {
                                amountInput = ""
                                amountPrompt = AmountPrompt(id: index, ingredient: ingredient.text(scaledBy: scale),
                                                            amount: amount)
                            }
                        }
                    }
                }
            }

            if canScale, scale == 1 {
                Text(L("Halte eine Zutat gedrückt, um alles auf die Menge umzurechnen, die du hast."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let recipeID = recipe.recipeID, recipe.ingredients.contains(where: { !$0.isSectionHeader }) {
                Button(L("Zur Einkaufsliste hinzufügen"), systemImage: "cart.badge.plus") { addingToShoppingList = true }
                    .buttonStyle(.glass)
                    .sheet(isPresented: $addingToShoppingList) {
                        ShoppingListSheet(recipe: recipe, recipeID: recipeID, api: api, scale: scale) { list in
                            withAnimation {
                                notice = Notice(text: L("Zu „\(list)“ hinzugefügt"), symbol: "cart.fill.badge.plus")
                            }
                        }
                    }
            }
        }
        .alert(L("Wie viel hast du?"), isPresented: Binding(get: { amountPrompt != nil },
                                                            set: { if !$0 { amountPrompt = nil } }),
               presenting: amountPrompt) { prompt in
            TextField(RecipeFormat.quantity(prompt.amount * scale), text: $amountInput)
                .keyboardType(.decimalPad)
            Button(L("Umrechnen")) {
                if let have = RecipeFormat.amount(from: amountInput) { scale = have / prompt.amount }
            }
            Button(L("Abbrechen"), role: .cancel) {}
        } message: { prompt in
            Text(L("Statt „\(prompt.ingredient)“. Alle Zutaten werden passend umgerechnet."))
        }
    }

    @ViewBuilder
    private func scaleControls(servings base: Double?, canScale: Bool) -> some View {
        if scale != 1 {
            Button(L("Originalmenge"), systemImage: "arrow.counterclockwise") { scale = 1 }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
        }
        if let base {
            Stepper(value: Binding(get: { base * scale }, set: { scale = max(0.5, $0) / base }),
                    in: 0.5...100, step: base >= 2 ? 1 : 0.5) {
                Text(L("\(RecipeFormat.servings(base * scale)) Portionen"))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(scale == 1 ? Color.secondary : Color.brand)
            }
            .fixedSize()
        } else if canScale {
            // Without a number of servings, scale by a factor instead.
            Stepper(value: $scale, in: 0.5...20, step: 0.5) {
                Text(L("\(RecipeFormat.quantity(scale))×"))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(scale == 1 ? Color.secondary : Color.brand)
            }
            .fixedSize()
        }
    }

    /// The ingredient's text, with a scaled amount in the accent colour.
    private func ingredientLine(_ ingredient: RecipeIngredient, highlighted: Bool) -> AttributedString {
        let parts = ingredient.scaledText(by: scale)
        var amount = AttributedString(parts.amount ?? "")
        if highlighted {
            amount.foregroundColor = Color.brand
            amount.inlinePresentationIntent = .stronglyEmphasized
        }
        return AttributedString(parts.before) + amount + AttributedString(parts.after)
    }

    private func instructions(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionTitle(L("Zubereitung"))

            if recipe.instructions.isEmpty {
                Text(L("Keine Schritte erkannt.")).foregroundStyle(.secondary)
            }

            ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { index, step in
                let done = doneSteps.contains(index)
                VStack(alignment: .leading, spacing: 8) {
                    if let title = step.title?.nilIfBlank {
                        Text(title).font(.headline)
                    }
                    Button {
                        doneSteps.formSymmetricDifference([index])
                    } label: {
                        HStack(alignment: .top, spacing: 14) {
                            Text("\(index + 1)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(done ? Color.secondary : Color.white)
                                .frame(width: 32, height: 32)
                                .background(done ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(Color.brand),
                                            in: .circle)
                            Text(step.text)
                                .font(cookMode ? .title3 : .body)
                                .foregroundStyle(done ? .secondary : .primary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func notes(_ recipe: Recipe) -> some View {
        let notes = (recipe.notes ?? []).filter { $0.text?.nilIfBlank != nil }
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(L("Notizen"))
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    VStack(alignment: .leading, spacing: 4) {
                        if let title = note.title?.nilIfBlank { Text(title).font(.headline) }
                        Text(note.text ?? "")
                    }
                    .card()
                }
            }
        }
    }

    @ViewBuilder
    private func links(_ recipe: Recipe) -> some View {
        if let source = recipe.sourceURL {
            Link(destination: source) {
                Label(sourceLinkTitle(for: source), systemImage: "arrow.up.right.square")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
    }

    private func sourceLinkTitle(for url: URL) -> String {
        let kind = SourceKind(url: url)
        return kind.isVideo ? L("Video ansehen (\(kind.title))") : L("Originalrezept öffnen")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if recipe != nil {
            ToolbarItem(placement: .primaryAction) {
                Button(L("Bearbeiten"), systemImage: "pencil") { editing = true }
            }
        }
        if let keepScreenAwake {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    cookMode.toggle()
                    keepScreenAwake(cookMode)
                    // The pan alone doesn't say what cooking mode does.
                    withAnimation {
                        notice = cookMode
                            ? Notice(text: L("Kochmodus: Der Bildschirm bleibt an, die Schritte sind größer."),
                                     symbol: "frying.pan.fill")
                            : Notice(text: L("Kochmodus aus"), symbol: "frying.pan")
                    }
                } label: {
                    Label(cookMode ? L("Kochmodus beenden") : L("Kochmodus"),
                          systemImage: cookMode ? "frying.pan.fill" : "frying.pan")
                }
                .tint(cookMode ? Color.brand : nil)
            }
        }
        if let webURL {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: webURL)
            }
        }
    }

    private func load() async {
        do {
            recipe = try await api.recipe(slug: currentSlug)
            loadError = nil
        } catch {
            if recipe == nil { loadError = error.localizedDescription }
        }
    }
}

private struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.title2.bold())
            .fontDesign(.serif)
    }
}
