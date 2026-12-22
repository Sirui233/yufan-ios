import SwiftUI

struct ExerciseDialogView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let dateKey: String

    @State private var activity: String = ""
    @State private var minutesText: String = ""
    @State private var weightText: String = ""
    @State private var knownBurnText: String = ""
    @State private var aiEstimate: Double?
    @State private var aiKey: String = ""
    @State private var aiAssumption: String = ""
    @State private var analyzing: Bool = false
    @State private var alert: MessageAlert?

    init(dateKey: String = DayKey.string()) {
        self.dateKey = dateKey
        // Weight default is filled from AppModel in onAppear.
    }

    private var trimmedActivity: String { activity.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var requestKey: String { "\(trimmedActivity)\u{1F}\(plain(parseNumber(minutesText) ?? 0))\u{1F}\(plain(parseNumber(weightText) ?? 0))" }
    private var knownBurn: Double? { parseNumber(knownBurnText) }
    private var aiMatches: Bool { !aiKey.isEmpty && aiKey == requestKey && aiEstimate != nil }

    private var previewTitle: String {
        if let known = knownBurn, known > 0 { return "+\(Int(ExerciseCalculator.creditFromBurned(known))) kcal" }
        if trimmedActivity.isEmpty { return "请填写运动项目" }
        guard let m = parseNumber(minutesText), m > 0 else { return "填写时长后估算" }
        guard let w = parseNumber(weightText), w > 0 else { return "填写体重后估算" }
        let est = ExerciseCalculator.estimate(trimmedActivity, minutes: m, weightKg: w)
        if est.recognized { return "约 +\(Int(est.creditKcal)) kcal" }
        if aiMatches, let burned = aiEstimate {
            return "约 +\(Int(ExerciseCalculator.creditFromBurned(burned))) kcal"
        }
        return "本地暂无该运动"
    }

    private var previewNote: String {
        if let known = knownBurn, known > 0 { return "将计入当天可吃额度。" }
        if trimmedActivity.isEmpty { return "也可直接填写已知消耗。" }
        guard let m = parseNumber(minutesText), m > 0 else { return "按运动项目和体重估算。" }
        guard let w = parseNumber(weightText), w > 0 else { return "体重仅用于估算消耗。" }
        let est = ExerciseCalculator.estimate(trimmedActivity, minutes: m, weightKg: w)
        if est.recognized { return "按常见强度估算，计入当天可吃额度。" }
        if aiMatches {
            let extra = aiAssumption.isEmpty ? "" : "\n假设：\(aiAssumption)"
            return "AI 估算，计入当天可吃额度。\(extra)"
        }
        return "可让 AI 估算，或直接填写已知消耗。"
    }

    private var showAiButton: Bool {
        if let known = knownBurn, known > 0 { return false }
        if trimmedActivity.isEmpty { return false }
        guard let m = parseNumber(minutesText), m > 0, let w = parseNumber(weightText), w > 0 else { return false }
        if ExerciseCalculator.estimate(trimmedActivity, minutes: m, weightKg: w).recognized { return false }
        return !aiMatches
    }

    var body: some View {
        ZStack {
            Theme.surface.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("记录运动")
                            .font(.system(size: 21, weight: .bold)).foregroundColor(Theme.ink)
                        Text("填写运动项目、时长和体重；已知消耗可直接填写。")
                            .font(.system(size: 13)).foregroundColor(Theme.sub).padding(.top, 5)

                        FieldLabel("运动项目").padding(.top, 14).padding(.bottom, 6)
                        TextField("例如：快走、跑步、游泳", text: $activity).themedInput()

                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel("时长（分钟）")
                                TextField("例如：30", text: $minutesText).keyboardType(.decimalPad).themedInput()
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel("体重（kg）")
                                TextField("例如：60", text: $weightText).keyboardType(.decimalPad).themedInput()
                            }
                        }
                        .padding(.top, 10)

                        FieldLabel("已知消耗（kcal，可选）").padding(.top, 14).padding(.bottom, 6)
                        TextField("不知道可留空", text: $knownBurnText).keyboardType(.decimalPad).themedInput()

                        VStack(alignment: .leading, spacing: 5) {
                            Text("预计增加可吃额度")
                                .font(.system(size: 13)).foregroundColor(Theme.pinkDark)
                            Text(previewTitle)
                                .font(.system(size: 23, weight: .bold)).foregroundColor(Theme.ink)
                            Text(previewNote)
                                .font(.system(size: 12)).foregroundColor(Theme.sub)
                                .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            if showAiButton {
                                Button(action: askAi) {
                                    HStack(spacing: 6) {
                                        if analyzing { ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white)).scaleEffect(0.8) }
                                        Text(analyzing ? "正在估算…" : "让 AI 估算")
                                            .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity).frame(height: 46)
                                    .background(LinearGradient(colors: [Theme.accentStart, Theme.accentEnd], startPoint: .leading, endPoint: .trailing))
                                    .clipShape(RoundedRectangle(cornerRadius: 18))
                                }
                                .buttonStyle(.plain)
                                .disabled(analyzing)
                                .padding(.top, 8)
                            }
                        }
                        .padding(.horizontal, 15).padding(.vertical, 13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(LinearGradient(colors: [Theme.exPreviewStart, Theme.exPreviewEnd], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .padding(.top, 13)
                    }
                    .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                HStack(spacing: 6) {
                    Spacer()
                    Button("取消") { dismiss() }
                        .font(.system(size: 15, weight: .medium)).foregroundColor(Theme.sub)
                        .padding(.horizontal, 18).frame(height: 50).buttonStyle(.plain)
                    Button(action: submit) {
                        Text("记入运动").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                            .frame(width: 126, height: 50)
                            .background(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .leading, endPoint: .trailing))
                            .clipShape(RoundedRectangle(cornerRadius: 21))
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 14)
            }
        }
        .keyboardDoneToolbar()
        .alert(item: $alert) { info in Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了"))) }
        .onAppear {
            if weightText.isEmpty { weightText = plain(model.exerciseWeightKg) }
        }
    }

    private func askAi() {
        guard !analyzing else { return }
        let name = trimmedActivity
        guard !name.isEmpty else { alert = MessageAlert(title: "请填写运动项目", message: "例如：快走、游泳、力量训练。"); return }
        guard let m = parseNumber(minutesText), m > 0, m <= 1440 else {
            alert = MessageAlert(title: "时长无效", message: "请填写 1–1440 分钟。")
            return
        }
        guard let w = parseNumber(weightText), w > 0, w <= 500 else {
            alert = MessageAlert(title: "体重无效", message: "请填写 1–500 kg 的体重。")
            return
        }
        guard let cfg = model.aiConfig() else {
            alert = MessageAlert(title: "尚未配置 AI", message: "请先在设置中填写接口地址、模型和 API Key，或直接填写已知消耗。")
            return
        }
        let key = requestKey
        hideKeyboard()
        analyzing = true
        Task {
            do {
                let est = try await AiClient.estimateExerciseBurn(cfg: cfg, activity: name, minutes: m, weightKg: w)
                await MainActor.run {
                    aiEstimate = est.burnedKcal
                    aiKey = key
                    aiAssumption = est.assumption
                    analyzing = false
                }
            } catch {
                await MainActor.run {
                    analyzing = false
                    alert = MessageAlert(title: "估算失败", message: error.localizedDescription)
                }
            }
        }
    }

    private func submit() {
        let name = trimmedActivity
        guard !name.isEmpty else { alert = MessageAlert(title: "请填写运动项目", message: "写下做了什么运动。"); return }
        guard let minutes = parseNumber(minutesText), minutes > 0, minutes <= 1440 else {
            alert = MessageAlert(title: "时长无效", message: "请填写 1–1440 分钟。")
            return
        }
        let weight = parseNumber(weightText)
        let known = parseNumber(knownBurnText)
        let burned: Double
        let credit: Double
        var manualCalories = false
        var estimatedByAi = false
        if let known = known {
            guard known > 0, known <= 20000 else {
                alert = MessageAlert(title: "消耗无效", message: "请填写 0–20000 之间的已知消耗，或留空。")
                return
            }
            burned = known
            credit = ExerciseCalculator.creditFromBurned(known)
            manualCalories = true
        } else {
            guard let w = weight, w > 0, w <= 500 else {
                alert = MessageAlert(title: "体重无效", message: "请填写有效体重，或直接填写已知消耗。")
                return
            }
            let local = ExerciseCalculator.estimate(name, minutes: minutes, weightKg: w)
            if local.recognized {
                burned = local.burnedKcal
                credit = local.creditKcal
            } else if aiMatches, let ai = aiEstimate {
                burned = ai
                credit = ExerciseCalculator.creditFromBurned(ai)
                estimatedByAi = true
            } else {
                alert = MessageAlert(title: "暂无本地估算", message: "请先让 AI 估算，或直接填写已知消耗。")
                return
            }
        }
        guard credit > 0 else {
            alert = MessageAlert(title: "额度为 0", message: "请检查填写的数值。")
            return
        }
        let rec = ExerciseRecord(date: dateKey, name: name, minutes: minutes,
                                 weightKg: weight ?? 0, burnedKcal: burned, creditKcal: credit,
                                 manualCalories: manualCalories, estimatedByAi: estimatedByAi, createdAt: Date())
        model.addExercise(rec)
        if let w = weight, w > 0, w <= 500 { model.setExerciseWeightKg(w) }
        dismiss()
    }
}
