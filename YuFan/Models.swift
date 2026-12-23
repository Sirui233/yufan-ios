import Foundation

// MARK: - Formatting helpers

func plain(_ value: Double) -> String {
    guard value.isFinite else { return "0" }
    if abs(value) < 0.0000001 { return "0" }
    var s = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), value)
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s == "-0" ? "0" : s
}

func fmt1(_ value: Double) -> String {
    guard value.isFinite else { return "0.0" }
    return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
}

func round1(_ value: Double) -> Double {
    guard value.isFinite else { return 0 }
    return (value * 10).rounded() / 10
}

func roundTo10(_ value: Double) -> Int {
    Int((value / 10).rounded() * 10)
}

func parseNumber(_ text: String) -> Double? {
    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: ",", with: ".")
        .replacingOccurrences(of: "，", with: ".")
    guard !cleaned.isEmpty, let v = Double(cleaned), v.isFinite else { return nil }
    return v
}

// MARK: - Dates

enum DayKey {
    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(_ date: Date = Date()) -> String { keyFormatter.string(from: date) }

    static func date(_ key: String) -> Date? { keyFormatter.date(from: key) }

    static func todayHeader(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: date)
    }

    static func pretty(_ key: String) -> String {
        let today = string()
        if key == today { return "今天 · " + key.suffix(5).replacingOccurrences(of: "-", with: "月") + "日" }
        guard let d = date(key) else { return key }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = key.prefix(4) == today.prefix(4) ? "M月d日 EEE" : "yyyy年M月d日"
        return f.string(from: d)
    }
}

// MARK: - Meals

enum Meal: Int, CaseIterable, Codable, Identifiable {
    case breakfast = 0, morningSnack = 1, lunch = 2, afternoonSnack = 3, dinner = 4, lateSnack = 5
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .breakfast: return "早餐"
        case .morningSnack: return "上午加餐"
        case .lunch: return "午餐"
        case .afternoonSnack: return "下午加餐"
        case .dinner: return "晚餐"
        case .lateSnack: return "晚间加餐"
        }
    }

    static func defaultForNow(_ now: Date = Date()) -> Meal {
        let hour = Calendar.current.component(.hour, from: now)
        if hour >= 5 && hour < 10 { return .breakfast }
        if hour >= 10 && hour < 11 { return .morningSnack }
        if hour >= 11 && hour < 14 { return .lunch }
        if hour >= 14 && hour < 17 { return .afternoonSnack }
        if hour >= 17 && hour < 21 { return .dinner }
        return .lateSnack
    }

    static func defaultSnackForNow(_ now: Date = Date()) -> Meal {
        let hour = Calendar.current.component(.hour, from: now)
        if hour >= 5 && hour < 11 { return .morningSnack }
        if hour >= 11 && hour < 17 { return .afternoonSnack }
        return .lateSnack
    }
}

enum DiaryGroup: Int, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .breakfast: return "早餐"
        case .lunch: return "午餐"
        case .dinner: return "晚餐"
        case .snack: return "加餐"
        }
    }
    var meals: [Meal] {
        switch self {
        case .breakfast: return [.breakfast]
        case .lunch: return [.lunch]
        case .dinner: return [.dinner]
        case .snack: return [.morningSnack, .afternoonSnack, .lateSnack]
        }
    }
    var lowShare: Double {
        switch self {
        case .breakfast: return 0.20
        case .lunch: return 0.35
        case .dinner: return 0.25
        case .snack: return 0.05
        }
    }
    var highShare: Double {
        switch self {
        case .breakfast: return 0.30
        case .lunch: return 0.45
        case .dinner: return 0.35
        case .snack: return 0.10
        }
    }
}

// MARK: - Records

enum FoodSource: String, Codable {
    case label = "LABEL"
    case aiEstimate = "AI_ESTIMATE"
    case aiText = "AI_TEXT"
    case manual = "MANUAL"
    case localReference = "LOCAL_REF"
    case legacy = "LEGACY"

    var shortLabel: String {
        switch self {
        case .label: return "营养标签"
        case .aiEstimate: return "AI估算"
        case .aiText: return "AI文字"
        case .manual: return "手动"
        case .localReference: return "本地参考"
        case .legacy: return "旧版估算"
        }
    }

    var longLabel: String {
        switch self {
        case .label: return "营养标签"
        case .aiEstimate: return "AI 估算"
        case .aiText: return "AI 文字估算"
        case .manual: return "手动折算"
        case .localReference: return "本地食物参考"
        case .legacy: return "旧版估算"
        }
    }
}

struct FoodRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: String
    var meal: Meal
    /// User-facing description; also the title shown in the diary.
    var name: String
    var calories: Double
    var grams: Double
    var kcalPer100g: Double
    var densityUnit: String = "g"
    var source: FoodSource = .manual
    var sourceDetail: String = ""
    var note: String = ""
    var thumb: String = ""
    var createdAt: Date = Date()

    var displayUnit: String { densityUnit == "mL" ? "mL" : "g" }
}

struct ExerciseRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: String
    var name: String
    var minutes: Double
    var weightKg: Double
    var burnedKcal: Double
    var creditKcal: Double
    var manualCalories: Bool
    var estimatedByAi: Bool
    /// Optional for backward compatibility with records written before Apple Watch sync.
    /// "apple_watch" marks the single HealthKit-generated daily active-energy entry.
    var healthSource: String? = nil
    var createdAt: Date = Date()

    var isAppleWatchAuto: Bool { healthSource == "apple_watch" }
}

struct WeightRecord: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: String
    var weightKg: Double
    var createdAt: Date = Date()
}

// MARK: - Profile

enum Sex: Int, Codable, CaseIterable, Identifiable {
    case female = 1, male = 2, other = 3
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .female: return "女"
        case .male: return "男"
        case .other: return "其他/不便透露"
        }
    }
}

struct HealthProfile: Codable, Equatable {
    var sex: Sex
    var ageBase: Int
    var baseYear: Int
    var heightCm: Double
    var startWeightKg: Double
    var activityLevel: Int
    var targetWeightKg: Double?
    var autoTarget: Bool = true

    var hasTarget: Bool { targetWeightKg != nil }

    var currentAge: Int {
        let year = Calendar.current.component(.year, from: Date())
        let age = ageBase + max(0, year - baseYear)
        return max(10, min(120, age))
    }

    var sexLabel: String { sex.label }

    var activityLabel: String {
        switch activityLevel {
        case 2: return "轻度活动"
        case 3: return "中度活动"
        case 4: return "高度活动"
        case 5: return "极高活动"
        default: return "久坐少动"
        }
    }

    static func activityName(_ level: Int) -> String {
        switch level {
        case 2: return "轻度活动（每周1–3天轻运动）"
        case 3: return "中度活动（每周3–5天运动）"
        case 4: return "高度活动（每周6–7天运动）"
        case 5: return "极高活动（体力工作/每天高强度）"
        default: return "久坐少动（很少运动）"
        }
    }

    static let activityChoices = [1, 2, 3, 4, 5].map { (level: $0, name: activityName($0)) }
}

// MARK: - AI settings / results

enum AIProvider {
    static let names = ["DeepSeek", "OpenAI", "Google Gemini（兼容）", "通义千问 DashScope", "智谱 GLM",
                        "SiliconFlow 硅基流动", "OpenRouter", "自定义"]
    static let bases = [
        "https://api.deepseek.com",
        "https://api.openai.com/v1",
        "https://generativelanguage.googleapis.com/v1beta/openai",
        "https://dashscope.aliyuncs.com/compatible-mode/v1",
        "https://open.bigmodel.cn/api/paas/v4",
        "https://api.siliconflow.cn/v1",
        "https://openrouter.ai/api/v1",
        ""
    ]
    static let models = [
        "deepseek-flash",
        "gpt-4o-mini",
        "gemini-2.5-flash",
        "qwen-vl-plus",
        "glm-4v-flash",
        "Qwen/Qwen2.5-VL-72B-Instruct",
        "google/gemini-2.5-flash",
        ""
    ]
}

struct AISettings: Codable, Equatable {
    var provider: String = AIProvider.names[0]
    var baseUrl: String = AIProvider.bases[0]
    var model: String = AIProvider.models[0]
}

struct AIConfig {
    var baseUrl: String
    var model: String
    var apiKey: String
}

struct AIFoodResult: Equatable {
    var isLabel: Bool = false
    var foodName: String = ""
    var kcalPer100g: Double = 0
    var densityUnit: String = "g"
    var grams: Double = 0
    var confidence: Double = 0
    var confidenceLevel: String = "low"
    var confidenceReason: String = ""
    var improveTip: String = ""
    var note: String = ""
    var energyValueRaw: Double = 0
    var energyUnitRaw: String = ""
    var energyBasisRaw: String = ""
    var servingSize: Double = Double.nan
    var servingUnit: String = ""
    var labelSummary: String = ""
}

struct AIExerciseEstimate: Equatable {
    var burnedKcal: Double = 0
    var met: Double = 0
    var assumption: String = ""
}

struct AIBalance {
    var available: Bool = true
    var summary: String = ""
    var detail: String = ""
}

// MARK: - Functional food / exercise icons

enum Icons {
    private static let foods: [(String, String)] = [
        ("番茄炒蛋", "🍳"), ("西红柿炒蛋", "🍳"), ("炒蛋", "🍳"), ("鸡蛋", "🥚"), ("蛋炒饭", "🍚"),
        ("炒饭", "🍚"), ("米饭", "🍚"), ("饭团", "🍙"), ("盖饭", "🍛"), ("米饭", "🍚"),
        ("拉面", "🍜"), ("面条", "🍜"), ("方便面", "🍜"), ("米线", "🍜"), ("意面", "🍝"), ("面", "🍜"),
        ("粥", "🥣"), ("燕麦", "🥣"), ("oat", "🥣"), ("汤", "🍲"), ("火锅", "🍲"), ("麻辣烫", "🍲"),
        ("饺子", "🥟"), ("馄饨", "🥟"), ("包子", "🥟"), ("寿司", "🍣"), ("三明治", "🥪"), ("汉堡", "🍔"),
        ("披萨", "🍕"), ("薯条", "🍟"), ("炸鸡", "🍗"), ("鸡腿", "🍗"), ("鸡翅", "🍗"), ("鸡肉", "🍗"),
        ("牛排", "🥩"), ("牛肉", "🥩"), ("猪肉", "🥩"), ("烤肉", "🥩"), ("培根", "🥓"),
        ("虾", "🦐"), ("螃蟹", "🦀"), ("鱼", "🐟"), ("海鲜", "🦞"), ("沙拉", "🥗"), ("生菜", "🥬"),
        ("西兰花", "🥦"), ("番茄", "🍅"), ("西红柿", "🍅"), ("胡萝卜", "🥕"), ("玉米", "🌽"),
        ("黄瓜", "🥒"), ("茄子", "🍆"), ("土豆", "🥔"), ("洋葱", "🧅"), ("蘑菇", "🍄"),
        ("牛油果", "🥑"), ("豆腐", "🫘"), ("苹果", "🍎"), ("香蕉", "🍌"), ("橙子", "🍊"),
        ("西瓜", "🍉"), ("草莓", "🍓"), ("葡萄", "🍇"), ("蛋糕", "🍰"), ("面包", "🍞"),
        ("牛奶", "🥛"), ("奶茶", "🧋"), ("咖啡", "☕"), ("可乐", "🥤"), ("冰淇淋", "🍦"),
        ("rice", "🍚"), ("egg", "🥚"), ("beef", "🥩"), ("cake", "🍰")
    ]

    static func food(_ name: String) -> String {
        let lower = name.lowercased()
        for (key, icon) in foods where lower.contains(key.lowercased()) { return icon }
        return "🍽️"
    }

    static func exercise(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("跑") || n.contains("run") || n.contains("jog") { return "🏃" }
        if n.contains("走") || n.contains("散步") || n.contains("walk") || n.contains("hike") || n.contains("爬山") { return "🚶" }
        if n.contains("骑") || n.contains("bike") || n.contains("cycl") || n.contains("单车") { return "🚴" }
        if n.contains("游泳") || n.contains("swim") { return "🏊" }
        if n.contains("瑜伽") || n.contains("yoga") || n.contains("拉伸") || n.contains("普拉提") { return "🧘" }
        if n.contains("力量") || n.contains("举铁") || n.contains("撸铁") || n.contains("深蹲") || n.contains("weight") || n.contains("lift") { return "🏋️" }
        if n.contains("篮球") || n.contains("basket") { return "🏀" }
        if n.contains("足球") || n.contains("soccer") || n.contains("football") { return "⚽" }
        if n.contains("羽毛球") || n.contains("badminton") { return "🏸" }
        if n.contains("乒乓") || n.contains("pingpong") || n.contains("tabletennis") { return "🏓" }
        if n.contains("跳") || n.contains("jump") || n.contains("hiit") { return "🤸" }
        if n.contains("拳") || n.contains("box") || n.contains("搏击") { return "🥊" }
        if n.contains("网球") || n.contains("tennis") { return "🎾" }
        return "🏃"
    }
}
