import Foundation

/// Local-only nutrition memory. Mirrors Android FoodMemoryStore.java:
/// - bundled soft reference table distilled from public Boohee/Mint data;
/// - user-confirmed density + usual portion per same food, reused across dates;
/// - explicit weights affect only today's total, not the usual portion;
/// - brands, "双层" and other qualifiers stay distinct.
final class FoodMemoryStore {
    static let shared = FoodMemoryStore()

    private struct Ref {
        let name: String
        let key: String
        let kcal: Double
        let category: String
        let servingGrams: Double
    }

    private struct Anchor {
        var name: String
        var keys: [String]
        var density: Double
        var grams: Double
        var uses: Int
        var updatedAt: TimeInterval
    }

    private let lock = NSRecursiveLock()
    private let anchorsKey = "yufan_food_memory.anchors_v1"
    private let maxAnchors = 400
    private let maxHints = 3
    private let defaults = UserDefaults.standard
    private var refs: [Ref] = []
    private var exactRefs: [String: [Ref]] = [:]
    private var anchors: [Anchor] = []

    private static let weightRegex = try! NSRegularExpression(pattern: "(?i)(\\d+(?:\\.\\d+)?)\\s*(kg|千克|公斤|g|克)")
    private static let approxRegex = try! NSRegularExpression(pattern: "大约|大概|差不多|左右|上下|约莫")
    private static let countRegex = try! NSRegularExpression(pattern: "(?:[一二两三四五六七八九十半几]+|\\d+(?:\\.\\d+)?)\\s*(?:个|份|只|碗|杯|块|片|根|颗|勺|盒|袋|瓶|串|盘)")
    private static let bracketRegex = try! NSRegularExpression(pattern: "\\(([^()]*)\\)")
    private static let stateWords = ["不去皮", "不带皮", "带有皮", "带皮", "连皮", "不去骨", "带骨", "有骨", "无骨", "去骨", "去皮"]

    /// One tappable offline match for the food-name form.
    struct Suggestion: Identifiable {
        let id = UUID()
        let name: String
        let kcalPer100g: Double
        let servingGrams: Double
        let category: String
    }

    private static let referenceAliases: [(String, String)] = [
        ("牛肉汉堡", "单层汉堡(夹肉饼，加调料酱和蔬菜)"),
        ("牛肉汉堡", "麦当劳 汉堡包"),
        ("牛肉汉堡", "麦当劳 双层吉士汉堡"),
        ("双层牛肉汉堡", "麦当劳 双层吉士汉堡"),
        ("双层牛肉汉堡", "双层奶酪汉堡(夹奶酪，双层肉饼、双层面包，加调料酱和蔬菜)"),
        ("牛肉芝士汉堡", "麦当劳 吉士汉堡包"),
        ("牛肉芝士汉堡", "单层奶酪汉堡(夹奶酪、单层肉饼，加调料酱)"),
        ("芝士牛肉汉堡", "麦当劳 吉士汉堡包"),
        ("吉士汉堡", "麦当劳 吉士汉堡包"),
        ("牛肉芝士汉堡包", "单层奶酪汉堡(夹奶酪、单层肉饼，加调料酱)"),
        ("蓝蛙传统牛肉汉堡", "蓝蛙 传统牛肉汉堡"),
        ("传统牛肉汉堡", "蓝蛙 传统牛肉汉堡")
    ]

    private init() {
        loadReferences()
        loadAnchors()
    }

    // MARK: Reference table

    private func loadReferences() {
        guard let url = Bundle.main.url(forResource: "food_reference", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        for line in text.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            let p = line.components(separatedBy: "\t")
            guard p.count >= 2 else { continue }
            let name = p[0].trimmingCharacters(in: .whitespaces)
            guard let kcal = Double(p[1].trimmingCharacters(in: .whitespaces)), kcal > 0, kcal <= 1000, !name.isEmpty else { continue }
            var serving = 0.0
            if p.count > 3, let g = Double(p[3].trimmingCharacters(in: .whitespaces)), g > 0, g <= 2000 { serving = g }
            let category = p.count > 2 ? p[2].trimmingCharacters(in: .whitespaces) : ""
            let key = Self.normalizeName(name)
            if key.isEmpty { continue }
            let r = Ref(name: name, key: key, kcal: kcal, category: category, servingGrams: serving)
            refs.append(r)
            exactRefs[key, default: []].append(r)
        }
    }

    private static func replacing(_ regex: NSRegularExpression, with template: String, in text: String) -> String {
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    /// Same canonicalisation as Android: keep brand/variant words, drop punctuation,
    /// approximate words, quantities and weights, so "一个牛肉汉堡 200克" == "牛肉汉堡".
    static func normalizeName(_ raw: String?) -> String {
        guard let raw = raw else { return "" }
        var s = raw.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        s = replacing(weightRegex, with: " ", in: s)
        s = replacing(approxRegex, with: " ", in: s)
        s = replacing(countRegex, with: " ", in: s)
        s = s.replacingOccurrences(of: "^约|约$", with: " ", options: .regularExpression)
        var out = ""
        for scalar in s.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            out.unicodeScalars.append(scalar)
        }
        return out
    }

    private static func stripLookupStates(_ normalized: String) -> String {
        var s = normalized
        var changed = true
        while changed {
            changed = false
            for state in stateWords where s.contains(state) {
                s = s.replacingOccurrences(of: state, with: "")
                changed = true
            }
        }
        while s.hasSuffix("的") { s.removeLast() }
        return s
    }

    /// Lookup key tolerant of Chinese explanatory parentheses and 去皮/带皮/去骨 state phrases.
    /// 卤鸭腿去皮（去皮 卤鸭腿） -> 卤鸭腿. Real variants like 牛肉汉堡（双层） are preserved.
    static func lookupCore(_ raw: String?) -> String {
        guard let raw = raw else { return "" }
        let s = raw.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ns = s as NSString
        let matches = bracketRegex.matches(in: s, range: NSRange(location: 0, length: ns.length))
        let mutable = NSMutableString(string: s)
        for m in matches.reversed() {
            let outer = ns.replacingCharacters(in: m.range, with: " ")
            let outerCore = stripLookupStates(normalizeName(outer))
            let innerCore = stripLookupStates(normalizeName(ns.substring(with: m.range(at: 1))))
            let removable = innerCore.isEmpty || (!outerCore.isEmpty && (outerCore.contains(innerCore) || innerCore.contains(outerCore)))
            if removable { mutable.replaceCharacters(in: m.range, with: " ") }
        }
        let core = stripLookupStates(normalizeName(mutable as String))
        return core.isEmpty ? normalizeName(raw) : core
    }

    /// Sum of explicitly stated edible grams (kg converted), nil when none are stated.
    static func parseExplicitGrams(_ raw: String?) -> Double? {
        guard let raw = raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let text = raw.precomposedStringWithCompatibilityMapping
        let ns = text as NSString
        var total = 0.0
        var any = false
        for m in weightRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let n = Double(ns.substring(with: m.range(at: 1))) else { continue }
            let unit = ns.substring(with: m.range(at: 2)).lowercased()
            let v = (unit == "kg" || unit == "千克" || unit == "公斤") ? n * 1000.0 : n
            if v > 0 && v <= 100000 { total += v; any = true }
        }
        return any && total > 0 && total <= 100000 ? total : nil
    }

    private static func shortName(_ s: String, _ maxLen: Int) -> String {
        let t = s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count <= maxLen ? t : String(t.prefix(maxLen - 1)) + "…"
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return .nan }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2.0
    }

    private func aggregatedKcal(_ key: String) -> Double {
        guard let bucket = exactRefs[key], !bucket.isEmpty else { return .nan }
        return Self.median(bucket.map { $0.kcal })
    }

    private func aggregatedServing(_ key: String) -> Double {
        guard let bucket = exactRefs[key] else { return 0 }
        let vals = bucket.map { $0.servingGrams }.filter { $0 > 0 }
        return vals.isEmpty ? 0 : Self.median(vals)
    }

    private func aliasRefs(_ normalizedQuery: String) -> [Ref] {
        var out: [Ref] = []
        var seen = Set<String>()
        for (alias, target) in Self.referenceAliases where Self.normalizeName(alias) == normalizedQuery {
            let targetKey = Self.normalizeName(target)
            guard seen.insert(targetKey).inserted else { continue }
            let kcal = aggregatedKcal(targetKey)
            guard !kcal.isNaN else { continue }
            let rawName = exactRefs[targetKey]?.first?.name ?? target
            out.append(Ref(name: rawName, key: targetKey, kcal: kcal, category: "参考匹配", servingGrams: aggregatedServing(targetKey)))
        }
        return out
    }

    private func aggregatedExactRef(_ key: String) -> Ref? {
        guard let bucket = exactRefs[key], let first = bucket.first else { return nil }
        return Ref(name: first.name, key: key, kcal: aggregatedKcal(key), category: first.category, servingGrams: aggregatedServing(key))
    }

    private func referenceForFoodName(_ name: String) -> Ref? {
        let key = Self.normalizeName(name)
        if key.isEmpty { return nil }
        if let exact = aggregatedExactRef(key) { return exact }
        let alias = aliasRefs(key)
        return alias.first
    }

    private func referenceForLooseName(_ name: String?) -> Ref? {
        let key = Self.lookupCore(name)
        if key.isEmpty { return nil }
        if let exact = aggregatedExactRef(key) { return exact }
        return aliasRefs(key).first
    }

    /// Offline name search for the entry form. No network or model call is involved.
    func suggest(_ query: String, limit: Int = 6) -> [Suggestion] {
        lock.lock(); defer { lock.unlock() }
        guard !refs.isEmpty, limit > 0 else { return [] }
        let rawQ = Self.normalizeName(query)
        let coreQ = Self.lookupCore(query)
        if rawQ.isEmpty && coreQ.isEmpty { return [] }
        var lookupKeys: [String] = []
        if !rawQ.isEmpty { lookupKeys.append(rawQ) }
        if !coreQ.isEmpty && coreQ != rawQ { lookupKeys.append(coreQ) }
        var out: [Suggestion] = []
        var seen = Set<String>()
        for q in lookupKeys {
            for r in aliasRefs(q) where out.count < limit {
                let dedup = r.key + "|" + String(Int((r.kcal * 10).rounded()))
                if seen.insert(dedup).inserted {
                    out.append(Suggestion(name: r.name, kcalPer100g: r.kcal, servingGrams: r.servingGrams, category: "参考匹配"))
                }
            }
        }
        if out.count >= limit { return out }
        var bestFor: [String: Int] = [:]
        var refFor: [String: Ref] = [:]
        for r in refs {
            var sc = -1
            for q in lookupKeys { sc = max(sc, Self.generalScore(q, r.key)) }
            if bestFor[r.key] == nil || sc > bestFor[r.key]! {
                bestFor[r.key] = sc
                refFor[r.key] = r
            }
        }
        let keys = bestFor.keys.sorted {
            let a = bestFor[$0]!, b = bestFor[$1]!
            return a != b ? a > b : $0.count < $1.count
        }
        let minLen = min(rawQ.isEmpty ? Int.max : rawQ.count, coreQ.isEmpty ? Int.max : coreQ.count)
        let threshold = minLen <= 1 ? 700 : 850
        for k in keys {
            if out.count >= limit { break }
            guard let sc = bestFor[k], sc >= threshold, let r = refFor[k] else { break }
            let kcal = aggregatedKcal(k)
            if kcal.isNaN { continue }
            let dedup = k + "|" + String(Int((kcal * 10).rounded()))
            if !seen.insert(dedup).inserted { continue }
            out.append(Suggestion(name: r.name, kcalPer100g: kcal, servingGrams: aggregatedServing(k), category: r.category))
        }
        return out
    }

    private static func generalScore(_ q: String, _ n: String) -> Int {
        if q.isEmpty || n.isEmpty { return -1 }
        if q == n { return 10000 - n.count }
        if q.count >= 2 && n.count > q.count && n.contains(q) { return 6500 - (n.count - q.count) }
        if n.count >= 2 && q.count > n.count && q.contains(n) { return 6000 - (q.count - n.count) * 20 - n.count }
        let qc = Array(q), nc = Array(n)
        var qb = Set<String>()
        if qc.count >= 2 { for i in 0..<(qc.count - 1) { qb.insert(String(qc[i...i + 1])) } }
        var overlap = 0
        if nc.count >= 2 { for i in 0..<(nc.count - 1) where qb.contains(String(nc[i...i + 1])) { overlap += 1 } }
        let qTotal = max(0, qc.count - 1), nTotal = max(0, nc.count - 1)
        let dice = (qTotal + nTotal == 0) ? 0 : 2.0 * Double(overlap) / Double(qTotal + nTotal)
        var common = 0
        for ch in Set(qc) where nc.contains(ch) { common += 1 }
        var score = Int((dice * 1000.0).rounded()) + common * 30
        if qc.count >= 2 && n.contains(String(qc[(qc.count - 2)...])) { score += 400 }
        if qc.count >= 4 && n.contains(String(qc[0...1])) { score += 250 }
        return score
    }

    /// Tiny bounded soft-reference hint added only to a NEW text food request.
    func buildReferenceHint(_ description: String) -> String {
        lock.lock(); defer { lock.unlock() }
        let rawQ = Self.normalizeName(description)
        let q = (!rawQ.isEmpty && (!aliasRefs(rawQ).isEmpty || exactRefs[rawQ] != nil)) ? rawQ : Self.lookupCore(description)
        guard refs.count > 0, q.count >= 2 else { return "" }
        var picked = aliasRefs(q)
        if picked.isEmpty {
            var bestFor: [String: Int] = [:]
            var refFor: [String: Ref] = [:]
            for r in refs {
                let sc = Self.generalScore(q, r.key)
                if bestFor[r.key] == nil || sc > bestFor[r.key]! {
                    bestFor[r.key] = sc
                    refFor[r.key] = r
                }
            }
            let keys = bestFor.keys.sorted {
                let a = bestFor[$0]!, b = bestFor[$1]!
                return a != b ? a > b : $0.count < $1.count
            }
            for k in keys where picked.count < maxHints {
                guard let sc = bestFor[k], sc >= 850, let r = refFor[k] else { break }
                let kcal = aggregatedKcal(k)
                if !kcal.isNaN { picked.append(Ref(name: r.name, key: k, kcal: kcal, category: r.category, servingGrams: aggregatedServing(k))) }
            }
        }
        guard !picked.isEmpty else { return "" }
        var text = "本地参考资料（仅作软参考，不是绝对标准；以本次描述、品牌、做法和实际份量为准）："
        for r in picked.prefix(maxHints) {
            text += "\n- \(Self.shortName(r.name, 42))：约\(fmt(r.kcal)) kcal/100g"
            if r.servingGrams > 0 { text += "；参考份量约\(fmt(r.servingGrams))g" }
        }
        return text
    }

    // MARK: Confirmed user memory

    private func loadAnchors() {
        guard let raw = defaults.string(forKey: anchorsKey),
              let data = raw.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data),
              let arr = parsed as? [[String: Any]] else { return }
        anchors = arr.compactMap { o in
            guard let name = o["name"] as? String, let keys = o["keys"] as? [String],
                  let density = o["density"] as? Double, let grams = o["grams"] as? Double,
                  !name.isEmpty, !keys.isEmpty, validDensity(density), grams > 0, grams <= 100000 else { return nil }
            return Anchor(name: name, keys: keys, density: density, grams: grams,
                          uses: o["uses"] as? Int ?? 0, updatedAt: o["updatedAt"] as? Double ?? 0)
        }
    }

    private func saveAnchors() {
        let arr: [[String: Any]] = anchors.map {
            ["name": $0.name, "keys": $0.keys, "density": $0.density, "grams": $0.grams, "uses": $0.uses, "updatedAt": $0.updatedAt]
        }
        if let data = try? JSONSerialization.data(withJSONObject: arr, options: []),
           let raw = String(data: data, encoding: .utf8) {
            defaults.set(raw, forKey: anchorsKey)
        }
    }

    private func validDensity(_ d: Double) -> Bool {
        return d.isFinite && d >= 0 && d <= 20000
    }

    private func anchorIndex(for key: String) -> Int? {
        guard !key.isEmpty else { return nil }
        return anchors.firstIndex { $0.keys.contains(key) }
    }

    var anchorCount: Int {
        lock.lock(); defer { lock.unlock() }
        return anchors.count
    }

    /// Save the final user-confirmed values. Arbitrary explicit weights never overwrite the usual portion.
    func remember(description: String, modelName: String?, kcalPer100g: Double, grams: Double) {
        lock.lock(); defer { lock.unlock() }
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = Self.normalizeName(desc)
        guard !primary.isEmpty, validDensity(kcalPer100g), grams > 0, grams <= 100000 else { return }
        let alias = Self.normalizeName(modelName)
        var newKeys = [primary]
        var idx = anchorIndex(for: primary)
        if idx == nil, !alias.isEmpty {
            if let owner = anchorIndex(for: alias) {
                if anchors[owner].keys.contains(primary) {
                    idx = owner
                    newKeys.append(alias)
                }
                // Otherwise alias belongs to another generic/different food: never contaminate it.
            } else {
                newKeys.append(alias)
            }
        }
        let existed = idx != nil
        let explicitAmount = Self.parseExplicitGrams(desc) != nil
        let now = Date().timeIntervalSince1970
        if idx == nil {
            anchors.append(Anchor(name: Self.shortName(desc, 48), keys: [], density: 0, grams: 0, uses: 0, updatedAt: now))
            idx = anchors.count - 1
        }
        guard let i = idx else { return }
        for k in newKeys where !k.isEmpty && !anchors[i].keys.contains(k) { anchors[i].keys.append(k) }
        anchors[i].density = round1(kcalPer100g)
        if !existed || !explicitAmount { anchors[i].grams = round1(grams) }
        anchors[i].uses += 1
        anchors[i].updatedAt = now
        while anchors.count > maxAnchors {
            guard let oldest = anchors.indices.min(by: { anchors[$0].updatedAt < anchors[$1].updatedAt }) else { break }
            anchors.remove(at: oldest)
        }
        saveAnchors()
    }

    func clearMemory() {
        lock.lock(); defer { lock.unlock() }
        anchors = []
        saveAnchors()
    }

    /// Old confirmed diary records seed missing anchors; duplicates use median density/portion.
    func seed(from records: [FoodRecord]) {
        lock.lock(); defer { lock.unlock() }
        var groups: [String: [FoodRecord]] = [:]
        for r in records {
            guard r.source != .label, r.source != .legacy, r.grams > 0, r.kcalPer100g > 0, validDensity(r.kcalPer100g) else { continue }
            let k = Self.normalizeName(r.name)
            if k.isEmpty { continue }
            groups[k, default: []].append(r)
        }
        guard !groups.isEmpty else { return }
        var changed = false
        let now = Date().timeIntervalSince1970
        for (k, rs) in groups where anchorIndex(for: k) == nil {
            let display = rs.map { $0.name }.min(by: { $0.count < $1.count }) ?? k
            anchors.append(Anchor(name: Self.shortName(display, 48), keys: [k],
                                  density: round1(Self.median(rs.map { $0.kcalPer100g })),
                                  grams: round1(Self.median(rs.map { $0.grams })),
                                  uses: rs.count, updatedAt: now))
            changed = true
        }
        if changed { saveAnchors() }
    }

    private func round1(_ v: Double) -> Double { return (v * 10.0).rounded() / 10.0 }

    private func fmt(_ v: Double) -> String {
        if abs(v - v.rounded()) < 0.005 { return String(Int(v.rounded())) }
        return String(format: "%.1f", v)
    }

    /// Already confirmed same food -> zero-network answer. Explicit weight still wins.
    func cachedTextResult(description: String) -> AIFoodResult? {
        lock.lock(); defer { lock.unlock() }
        let key = Self.normalizeName(description)
        guard let i = anchorIndex(for: key) else { return nil }
        var r = AIFoodResult()
        r.isLabel = false
        r.foodName = anchors[i].name
        r.kcalPer100g = anchors[i].density
        r.grams = Self.parseExplicitGrams(description) ?? anchors[i].grams
        r.densityUnit = "g"
        r.confidence = 0.85
        r.confidenceLevel = "high"
        r.confidenceReason = "沿用你上次确认过的同款食物数据。"
        r.improveTip = "换品牌、做法或份量时请先修改描述；也可直接手动改动数值。"
        r.note = "沿用上次确认的同款数据，未重新调用 AI"
        anchors[i].uses += 1
        anchors[i].updatedAt = Date().timeIntervalSince1970
        saveAnchors()
        return r
    }

    /// Fuse one fresh model result with confirmed memory and soft local references.
    func refineAiFoodResult(_ r: inout AIFoodResult, userDescription: String?) {
        guard !r.isLabel, r.kcalPer100g > 0, r.grams > 0 else { return }
        if let explicit = Self.parseExplicitGrams(userDescription) { r.grams = explicit }
        lock.lock(); defer { lock.unlock() }
        let resultKey = Self.normalizeName(r.foodName)
        let textKey = Self.normalizeName(userDescription)
        var anchor: Anchor?
        if let i = anchorIndex(for: resultKey) {
            if textKey.isEmpty || anchors[i].keys.contains(textKey) { anchor = anchors[i] }
        }
        if let a = anchor {
            var portionReused = false
            if Self.parseExplicitGrams(userDescription) == nil, a.grams > 0 {
                let ratio = r.grams / a.grams
                if ratio >= 0.60 && ratio <= 1.70 {
                    r.grams = a.grams
                    portionReused = true
                }
            }
            r.kcalPer100g = a.density
            r.note = portionReused
                ? "沿用上次确认的「\(Self.shortName(a.name, 16))」热量密度和份量"
                : "沿用上次确认的「\(Self.shortName(a.name, 16))」热量密度"
            if r.confidence < 0.80 { r.confidence = 0.80 }
            r.confidenceLevel = "high"
            r.confidenceReason = "同款食物已参考你上次确认并保存的数据。"
            r.improveTip = "如换成别的品牌、做法或明显不同份量，请修改描述后评估。"
            return
        }
        let strictRef = referenceForFoodName(r.foodName)
        let wordingIsExact = textKey.isEmpty || (strictRef != nil && textKey == strictRef!.key)
        if let ref = strictRef, ref.kcal > 0, wordingIsExact {
            // Known Mint/offline food: Mint is primary for energy density; configured AI only
            // estimates how much was eaten. Unknown foods never enter this branch.
            r.kcalPer100g = ref.kcal
            r.confidence = max(r.confidence, 0.92)
            r.confidenceLevel = "high"
            r.confidenceReason = "薄荷健康公开资料已收录「\(Self.shortName(ref.name, 22))」约\(fmt(ref.kcal))千卡/100克；其他食物数据库也认同这个热量水平，所以热量密度可信。实际份量由AI结合你的描述估算。"
            r.improveTip = "如品牌、做法或实际克重不同，可直接在表单里微调。"
            r.note = "薄荷参考资料确认热量密度，AI估算实际份量"
            return
        }
        // Detailed wording such as 卤鸭腿去皮 is not identical to the stored generic entry.
        // Recognise the base food for confidence, but let AI handle state-specific values.
        var loose: Ref? = strictRef
        if loose == nil { loose = referenceForLooseName(r.foodName) }
        if loose == nil, !textKey.isEmpty { loose = referenceForLooseName(userDescription) }
        if let base = loose, base.kcal > 0 {
            r.confidence = max(r.confidence, 0.85)
            r.confidenceLevel = "high"
            r.confidenceReason = "薄荷健康公开资料中匹配到「\(Self.shortName(base.name, 22))」约\(fmt(base.kcal))千卡/100克；其他食物数据库也确认了这个基础食物，AI再结合你的去皮、做法等详细描述估算。"
            r.improveTip = "如果实际做法或可食部差异很大，可手动修正热量或克重。"
            r.note = "已匹配薄荷参考「\(Self.shortName(base.name, 16))」，AI按详细描述估算"
        }
    }
}
