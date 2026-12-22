import Foundation

enum ExerciseCalculator {
    struct Estimate {
        var met: Double
        var recognized: Bool
        var burnedKcal: Double
        var creditKcal: Double
    }

    // Credited share of recorded exercise. UI shows raw burn separately and only this share is eat-back.
    static let allowanceShare = 0.90

    private static let table: [(Double, [String])] = [
        (11.0, ["冲刺", "短跑", "sprint"]),
        (10.0, ["快速跳绳", "快跳绳", "fastjumprope"]),
        (9.8, ["快跑", "快速跑", "6mph", "10kmh"]),
        (8.8, ["慢速跳绳", "慢跳绳"]),
        (9.0, ["跳绳", "jumprope", "skippingrope", "skipping"]),
        (9.8, ["蝶泳", "butterflystroke"]),
        (9.0, ["战绳", "battlerope"]),
        (8.5, ["动感单车", "spinning", "spinningclass"]),
        (8.0, ["高强度间歇", "hiit", "波比跳", "burpee", "开合跳", "jumpingjack", "高抬腿", "highknee"]),
        (8.0, ["快速骑行", "公路骑行", "fastcycling", "爬坡跑", "hillrunning"]),
        (8.0, ["自由泳", "freestyle", "仰泳", "backstroke"]),
        (8.0, ["拳击", "boxing", "搏击", "kickboxing"]),
        (8.0, ["攀岩", "climbing", "climb"]),
        (7.0, ["慢跑", "jogging", "jog"]),
        (8.0, ["跑步", "running", "run"]),
        (7.0, ["蛙泳", "breaststroke", "划船机", "rowingmachine", "rowing"]),
        (7.0, ["足球", "soccer", "football"]),
        (7.0, ["网球", "tennis", "轮滑", "rollerblading", "滑雪", "skiing"]),
        (6.5, ["篮球", "basketball", "有氧操", "健身操", "aerobics"]),
        (6.0, ["爬山", "登山", "hiking", "徒步", "爬楼", "爬楼梯", "stairclimbing", "stairmaster"]),
        (6.0, ["骑行", "骑车", "自行车", "cycling", "bike", "bicycle"]),
        (6.0, ["力量训练", "举铁", "撸铁", "抗阻训练", "weighttraining", "lifting", "strengthtraining", "深蹲", "硬拉"]),
        (6.0, ["蛙泳慢", "潜泳"]),
        (5.8, ["游泳", "swimming", "swim"]),
        (5.5, ["羽毛球", "badminton", "呼啦圈", "hulahoop"]),
        (5.0, ["椭圆机", "elliptical", "椭圆仪"]),
        (5.0, ["跳舞", "舞蹈", "dance", "dancing", "广场舞"]),
        (5.0, ["滑板", "skateboarding", "蹦床", "trampoline"]),
        (5.0, ["普拉提进阶", "力量瑜伽", "power yoga"]),
        (4.8, ["高尔夫", "golf"]),
        (4.5, ["慢广场舞"]),
        (4.3, ["快走", "健走", "briskwalk", "powerwalk", "爬坡走", "inclinewalk"]),
        (4.0, ["乒乓球", "pingpong", "tabletennis", "排球", "volleyball", "慢骑", "休闲骑行"]),
        (3.8, ["保龄球", "bowling", "园艺", "gardening"]),
        (3.5, ["走路", "步行", "walking", "walk", "遛狗", "dogwalking", "家务", "扫地", "拖地", "cleaning"]),
        (3.0, ["瑜伽", "yoga", "普拉提", "pilates", "太极", "tai chi", "taichi"]),
        (2.8, ["散步", "溜达", "stroll", "慢走", "slowwalk"]),
        (2.3, ["拉伸", "stretching", "stretch"])
    ]

    static func estimate(_ name: String, minutes: Double, weightKg: Double) -> Estimate {
        let normalized = name.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
        var met = 0.0
        var recognized = false
        outer: for row in table {
            for rawKey in row.1 {
                let key = rawKey.lowercased().replacingOccurrences(of: " ", with: "")
                if !key.isEmpty && normalized.contains(key) {
                    met = row.0
                    recognized = true
                    break outer
                }
            }
        }
        guard recognized else {
            return Estimate(met: 0, recognized: false, burnedKcal: 0, creditKcal: 0)
        }
        let burned = met * 3.5 * weightKg / 200.0 * minutes
        return Estimate(met: met, recognized: true, burnedKcal: burned,
                        creditKcal: creditFromBurned(burned))
    }

    static func creditFromBurned(_ burned: Double) -> Double {
        guard burned.isFinite, burned > 0 else { return 0 }
        return (burned * allowanceShare).rounded()
    }
}
