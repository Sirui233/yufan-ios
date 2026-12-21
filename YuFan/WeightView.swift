import SwiftUI

struct WeightView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showOnboarding = false
    @State private var showWeightEntry = false
    @State private var showTarget = false

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("体重")
                        .font(.system(size: 27, weight: .bold)).foregroundColor(Theme.ink)
                    Text("记录体重，查看变化趋势")
                        .font(.system(size: 13, weight: .medium)).foregroundColor(Theme.sub)
                        .padding(.top, 4).padding(.bottom, 16)

                    if let profile = model.profile {
                        content(profile: profile)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("先完成健康档案")
                                .font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
                            Text("填写后自动计算每日推荐热量，并记录体重变化。")
                                .font(.system(size: 13.5)).foregroundColor(Theme.sub)
                                .padding(.top, 6).padding(.bottom, 12)
                            PrimaryButton(title: "填写健康档案", height: 52, action: { showOnboarding = true })
                        }
                        .cardSurface()
                    }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(isPresented: $showOnboarding) { OnboardingView(editing: true).environmentObject(model) }
        .sheet(isPresented: $showWeightEntry) {
            WeightEntryView(prefill: model.weight(on: DayKey.string())?.weightKg ?? model.currentWeightKg, date: Date())
                .environmentObject(model)
        }
        .sheet(isPresented: $showTarget) {
            TargetWeightView(prefill: model.profile?.targetWeightKg ?? model.currentWeightKg).environmentObject(model)
        }
    }

    @ViewBuilder
    private func content(profile: HealthProfile) -> some View {
        let current = model.currentWeightKg
        let todayRecord = model.weight(on: DayKey.string())
        let bmi = HealthCalculator.bmi(weightKg: current, heightCm: profile.heightCm)

        // Current weight + goal
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("当前体重").font(.system(size: 14, weight: .medium)).foregroundColor(.white.opacity(0.92))
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(fmt1(current)).font(.system(size: 42, weight: .bold)).foregroundColor(.white)
                    Text("kg").font(.system(size: 15, weight: .medium)).foregroundColor(.white.opacity(0.92))
                }
                Text("BMI \(String(format: "%.1f", bmi)) · 已记录 \(model.weights.count) 天")
                    .font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Text(profile.targetWeightKg.map { "目标 \(fmt1($0)) kg" } ?? "未设目标")
                    .font(.system(size: 13.5, weight: .bold)).foregroundColor(.white)
                Text(goalLine(current: current, target: profile.targetWeightKg))
                    .font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.92))
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 20)
        .background(LinearGradient(colors: [Theme.summaryStart, Theme.weightEnd], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 4)
        .padding(.bottom, 14)

        // Trend + actions
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("体重变化曲线")
                    .font(.system(size: 17, weight: .bold)).foregroundColor(Theme.ink)
                Spacer()
                Text(todayRecord != nil ? "今日已记录" : "今日未记录")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(todayRecord != nil ? Theme.pinkDark : Theme.sub)
            }
            WeightChartView(records: model.weights, targetKg: profile.targetWeightKg)
                .padding(.top, 4)

            HStack(spacing: 8) {
                statBox("初始", value: fmt1(model.weights.first?.weightKg ?? profile.startWeightKg) + " kg")
                statBox("当前", value: fmt1(current) + " kg")
                statBox("目标", value: profile.targetWeightKg.map { fmt1($0) + " kg" } ?? "未设置")
            }

            PrimaryButton(title: todayRecord != nil ? "更新今日体重" : "记录今日体重",
                          height: 52, fontSize: 16.5, action: { showWeightEntry = true })
                .padding(.top, 13)
            OutlineButton(title: profile.hasTarget ? "修改目标体重" : "设定目标体重",
                          height: 46, action: { showTarget = true })
                .padding(.top, 9)
        }
        .cardSurface(radius: 26, padding: 17)
        .padding(.bottom, 14)

        // Recommendation
        if let rec = model.recommendation() {
            VStack(alignment: .leading, spacing: 5) {
                Text("今日推荐摄入")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(Theme.pinkDark)
                Text("\(rec.calories) kcal")
                    .font(.system(size: 30, weight: .bold)).foregroundColor(Theme.ink)
                Text("根据当前体重、健康档案与目标方向（\(rec.direction)）计算。")
                    .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
                Text(profile.autoTarget ? "已同步到首页额度，随体重自动更新。" : "首页使用手动目标，推荐值仅供参考。")
                    .font(.system(size: 12.5, weight: .medium)).foregroundColor(Theme.pinkDark)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Theme.recStart, Theme.recEnd], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.bottom, 16)
        }

        // History
        HStack {
            Text("历史记录")
                .font(.system(size: 20, weight: .bold)).foregroundColor(Theme.ink)
            Spacer()
            Text("\(model.weights.count) 条 · 左滑删除")
                .font(.system(size: 12.5, weight: .medium)).foregroundColor(Theme.sub)
        }
        .padding(.bottom, 10)

        if model.weights.isEmpty {
            Text("暂无体重记录")
                .font(.system(size: 13)).foregroundColor(Theme.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(radius: 24, padding: 16)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(model.weights.indices.reversed()), id: \.self) { i in
                    let wr = model.weights[i]
                    let deltaText: String = {
                        if i == 0 { return "第一条记录" }
                        let delta = wr.weightKg - model.weights[i - 1].weightKg
                        if abs(delta) < 0.05 { return "与上次持平" }
                        return "较上次 \(delta > 0 ? "+" : "")\(fmt1(delta)) kg"
                    }()
                    SwipeToDeleteRow(onDelete: { model.removeWeight(wr) }) {
                        HStack(spacing: 10) {
                            Text("⚖️").font(.system(size: 21))
                                .frame(width: 44, height: 44)
                                .background(Theme.pinkPale)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(DayKey.pretty(wr.date))
                                    .font(.system(size: 15, weight: .medium)).foregroundColor(Theme.ink)
                                Text(deltaText).font(.system(size: 11.5)).foregroundColor(Theme.sub)
                            }
                            Spacer()
                            Text(fmt1(wr.weightKg) + " kg")
                                .font(.system(size: 16, weight: .bold)).foregroundColor(Theme.pinkDark)
                        }
                        .padding(.vertical, 9)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 5)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: Color.black.opacity(0.07), radius: 7, x: 0, y: 3)
        }
        Text("估算仅供参考，不构成医疗建议。")
            .font(.system(size: 11.5)).foregroundColor(Theme.noteText)
            .frame(maxWidth: .infinity, alignment: .center).padding(.top, 16)
    }

    private func goalLine(current: Double, target: Double?) -> String {
        guard let t = target else { return "可在下方设置" }
        let diff = current - t
        if diff > 0.05 { return "还需减重 \(fmt1(diff)) kg" }
        if diff < -0.05 { return "距目标需增重 \(fmt1(-diff)) kg" }
        return "已达到目标"
    }

    private func statBox(_ label: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(label).font(.system(size: 11)).foregroundColor(Theme.sub)
            Text(value).font(.system(size: 14.5, weight: .bold)).foregroundColor(Theme.pinkDark).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Theme.pinkPale).clipShape(RoundedRectangle(cornerRadius: 15))
    }
}
