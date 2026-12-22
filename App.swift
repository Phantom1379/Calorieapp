import SwiftUI
import FoundationModels

@main struct ThaliApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct Food { let kcal: Double; let protein: Double; let unit: String }

// Approximate values per portion. Edit these to match your cooking.
let foods: [String: Food] = [
    "roti": Food(kcal: 110, protein: 3, unit: "1 medium, no ghee"),
    "paratha": Food(kcal: 260, protein: 5, unit: "1 plain"),
    "rice": Food(kcal: 210, protein: 4, unit: "1 bowl cooked"),
    "bulgur": Food(kcal: 150, protein: 5, unit: "1 bowl cooked"),
    "dal": Food(kcal: 180, protein: 10, unit: "1 bowl"),
    "chana": Food(kcal: 270, protein: 12, unit: "1 bowl curry"),
    "mixed vegetable sabzi": Food(kcal: 150, protein: 4, unit: "1 bowl"),
    "paneer sabzi": Food(kcal: 350, protein: 16, unit: "1 bowl"),
    "paneer": Food(kcal: 300, protein: 19, unit: "100 g"),
    "chicken curry": Food(kcal: 300, protein: 27, unit: "1 bowl"),
    "egg": Food(kcal: 75, protein: 6, unit: "1 egg"),
    "yoghurt": Food(kcal: 120, protein: 7, unit: "1 bowl"),
    "milk": Food(kcal: 120, protein: 8, unit: "1 glass, semi-skimmed"),
    "banana": Food(kcal: 100, protein: 1, unit: "1 medium"),
    "chia seeds": Food(kcal: 60, protein: 2, unit: "1 tbsp"),
    "shakkar": Food(kcal: 40, protein: 0, unit: "2 tsp"),
    "ghee": Food(kcal: 45, protein: 0, unit: "1 tsp")
]

@Generable struct Item {
    @Guide(description: "Matching name from the food list, or a short name if none matches")
    var name: String
    @Guide(description: "Number of portions", .range(0.25...10))
    var portions: Double
    @Guide(description: "Estimated kcal for one portion")
    var kcal: Int
    @Guide(description: "Estimated protein grams for one portion")
    var protein: Int
}
@Generable struct Meal { var items: [Item] }

struct Entry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var name: String
    var kcal: Int
    var protein: Int
    var exercise = false
}

struct ContentView: View {
    @State private var entries: [Entry] = Self.load()
    @State private var text = ""
    @State private var burn = ""
    @State private var manual = ""
    @State private var status = ""
    @State private var busy = false
    @AppStorage("target") private var target = 0

    var today: [Entry] { entries.filter { Calendar.current.isDateInToday($0.date) } }
    var eaten: Int { today.filter { !$0.exercise }.reduce(0) { $0 + $1.kcal } }
    var burned: Int { today.filter { $0.exercise }.reduce(0) { $0 + $1.kcal } }
    var protein: Int { today.reduce(0) { $0 + $1.protein } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(target > 0 ? "\(target - eaten + burned) kcal left" : "\(eaten) kcal eaten")
                        .font(.largeTitle.bold())
                    Text("Eaten \(eaten) · Burned \(burned) · Protein \(protein) g")
                }
                Section("Add food") {
                    TextField("2 roti, bowl of paneer sabzi", text: $text)
                    Button(busy ? "Estimating…" : "Estimate and add") { Task { await estimate() } }
                        .disabled(busy || text.isEmpty)
                    TextField("Or enter kcal yourself", text: $manual).keyboardType(.numberPad)
                    Button("Add calories") {
                        if let k = Int(manual) {
                            add(Entry(name: text.isEmpty ? "Food" : text, kcal: k, protein: 0))
                            manual = ""; text = ""
                        }
                    }
                    if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
                }
                Section("Add exercise") {
                    TextField("kcal burned, from your watch", text: $burn).keyboardType(.numberPad)
                    Button("Add exercise") {
                        if let k = Int(burn) {
                            add(Entry(name: "Exercise", kcal: k, protein: 0, exercise: true))
                            burn = ""
                        }
                    }
                }
                Section("Today (swipe to delete)") {
                    ForEach(today) { e in
                        LabeledContent(e.name, value: "\(e.kcal) kcal")
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { today[$0].id }
                        entries.removeAll { ids.contains($0.id) }
                        save()
                    }
                }
                Section("Daily calorie target") {
                    TextField("Target", value: $target, format: .number).keyboardType(.numberPad)
                }
            }
            .navigationTitle("Thali")
            .scrollDismissesKeyboard(.immediately)
        }
    }

    func estimate() async {
        guard case .available = SystemLanguageModel.default.availability else {
            status = "The on-device model isn’t ready. Turn on Apple Intelligence, or enter kcal yourself."
            return
        }
        busy = true
        defer { busy = false }
        let list = foods.map { "\($0.key) (\($0.value.unit))" }.joined(separator: "; ")
        let session = LanguageModelSession(instructions: "Split a meal into foods and count portions. Use these names and portion sizes where they fit: \(list)")
        do {
            let meal = try await session.respond(to: text, generating: Meal.self).content
            for i in meal.items {
                let known = foods[i.name.lowercased()]
                let k = (known?.kcal ?? Double(i.kcal)) * i.portions
                let p = (known?.protein ?? Double(i.protein)) * i.portions
                add(Entry(name: "\(i.portions.formatted()) × \(i.name)" + (known == nil ? " (AI guess)" : ""),
                          kcal: Int(k.rounded()), protein: Int(p.rounded())))
            }
            text = ""
            status = meal.items.isEmpty ? "No food found." : "Added. Check the portions."
        } catch {
            status = "Couldn’t estimate that. Try again or enter kcal yourself."
        }
    }

    func add(_ e: Entry) { entries.append(e); save() }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: "entries") }
    static func load() -> [Entry] {
        guard let d = UserDefaults.standard.data(forKey: "entries") else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: d)) ?? []
    }
}
