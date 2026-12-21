import Foundation

enum HealthCalculator {
    struct Recommendation {
        var age: Int
        var weightKg: Double
        var bmr: Double
        var activityFactor: Double
        var tdee: Double
        var adjustment: Int
        var calories: Int
        var direction: String
    }

    static func activityFactor(_ level: Int) -> Double {
        switch level {
        case 2: return 1.375
        case 3: return 1.55
        case 4: return 1.725
        case 5: return 1.9
        default: return 1.2
        }
    }

    static func calculate(profile: HealthProfile, weightKg: Double) -> Recommendation {
        let age = profile.currentAge
        var raw = 10.0 * weightKg + 6.25 * profile.heightCm - 5.0 * Double(age)
        switch profile.sex {
        case .male: raw += 5
        case .female: raw -= 161
        case .other: raw -= 78
        }
        let bmr = max(800, raw)
        let factor = activityFactor(profile.activityLevel)
        let tdee = bmr * factor
        var adjustment = 0
        var direction = "维持体重"
        if let target = profile.targetWeightKg {
            let diff = target - weightKg
            if diff < -0.2 {
                adjustment = -800
                direction = "减重"
            } else if diff > 0.2 {
                adjustment = 300
                direction = "增重"
            }
        }
        var target = tdee + Double(adjustment)
        if adjustment < 0 {
            let minimum: Double
            switch profile.sex {
            case .male: minimum = 1500
            case .female: minimum = 1200
            case .other: minimum = 1350
            }
            if target < minimum { target = minimum }
        }
        let calories = Int((target / 10).rounded() * 10)
        return Recommendation(age: age, weightKg: weightKg, bmr: bmr, activityFactor: factor,
                              tdee: tdee, adjustment: adjustment, calories: calories, direction: direction)
    }

    static func bmi(weightKg: Double, heightCm: Double) -> Double {
        guard heightCm > 0 else { return 0 }
        let m = heightCm / 100
        return weightKg / (m * m)
    }
}
