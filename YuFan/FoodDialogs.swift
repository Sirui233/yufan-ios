import SwiftUI

// MARK: - Add / confirm food

struct FoodConfirmView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let ai: AIFoodResult?
    let image: UIImage?
    let dateKey: String
    let onRetake: () -> Void

    @State private var descriptionText: String
    @State private var caloriesText: String
    @State private var gramsText: String
    @State private var meal: Meal
    @State private var sync: Bool = false
    @State private var refGrams: Double = 0
    @State private var refKcal: Double = 0
    @State private var currentResult: AIFoodResult?
    @State private var recordSource: FoodSource
    @State private var estimateDetail: String
    @State private var statusText: String
    @State private var analyzing: Bool = false
    @State private var alert: MessageAlert?

    private var manual: Bool { ai == nil }
    private var isLabel: Bool { ai?.isLabel ?? false }
    private var fixedDensity: Double { ai?.kcalPer100g ?? 0 }
    private var labelUnit: String { (ai?.densityUnit == "mL") ? "mL" : "g" }

    init(ai: AIFoodResult?, image: UIImage?, defaultMeal: Meal, knownAmount: Double?, dateKey: String = DayKey.string(), onRetake: @escaping () -> Void) {
        self.ai = ai
        self.image = image
        self.dateKey = dateKey
        self.onRetake = onRetake
        let isManual = ai == nil
        let label = ai?.isLabel ?? false
        let amount: Double?
        let kcal: Double?
        if label {
            amount = knownAmount
            if let a = knownAmount, let ai = ai { kcal = round1(ai.kcalPer100g * a / 100.0) } else { kcal = nil }
        } else if isManual {
            amount = nil
            kcal = nil
        } else if let ai = ai {
            amount = ai.grams
            kcal = round1(ai.kcalPer100g * ai.grams / 100.0)
        } else {
            amount = nil
            kcal = nil
        }
        _descriptionText = State(initialValue: isManual ? "" : (ai?.foodName ?? ""))
        _caloriesText = State(initialValue: kcal.map { plain($0) } ?? "")
        _gramsText = State(initialValue: amount.map { plain($0) } ?? "")
        _meal = State(initialValue: defaultMeal)
        _currentResult = State(initialValue: ai)
        _recordSource = State(initialValue: isManual ? .manual : (label ? .label : .aiEstimate))
        _estimateDetail = State(initialValue: "")
        let status: String
        if isManual {
            status = "填写食物、热量和克重；或写下描述后点底部「根据 AI 评估」。"
        } else if label, let ai = ai {
            status = "已按标签换算，可直接修改摄入量和餐次。" + (ai.note.isEmpty ? "" : "\n“\(ai.note)”")
        } else if let ai = ai {
            let note = ai.note.trimmingCharacters(in: .whitespacesAndNewlines)
            status = (note.isEmpty ? "" : "“\(note)”\n") + "估算结果可直接修改。"
        } else {
            status = ""
        }
        _statusText = State(initialValue: status)
    }

    private var pageTitle: String {
        if manual { return "手动记录" }
        if isLabel { return "营养标签" }
        return "识别结果"
    }

    private var densityText: String {
        if isLabel {
            return "热量密度：\(fmt1(fixedDensity)) kcal/100\(labelUnit) · 营养标签"
        }
        guard let k = parseNumber(caloriesText), let g = parseNumber(gramsText), k >= 0, g > 0 else {
            return "热量密度：填好热量和克重后自动折算"
        }
        let approx = (recordSource == .aiEstimate || recordSource == .aiText) ? "约 " : ""
        return "热量密度：\(approx)\(fmt1(k * 100.0 / g)) kcal/100g · \(recordSource.longLabel)"
    }

    private var previewText: String {
        if isLabel {
            guard let g = parseNumber(gramsText), g > 0 else { return "请输入实际摄入量，热量会按标签密度自动计算。" }
            let total = round1(fixedDensity * g / 100.0)
            return "标签换算：\(fmt1(fixedDensity)) kcal/100\(labelUnit) × \(plain(g))\(labelUnit) ÷ 100 = \(fmt1(total)) kcal"
        }
        guard let g = parseNumber(gramsText), g > 0, refGrams > 0, refKcal > 0 else {
            return "未开启同步：仅修改重量。"
        }
        if sync {
            let density = refKcal * 100.0 / refGrams
            let total = refKcal * g / refGrams
            return "按密度换算：\(fmt1(density)) kcal/100g × \(plain(g))g ÷ 100 = \(fmt1(total)) kcal"
        }
        return "未开启同步：仅修改重量。"
    }

    var body: some View {
        ZStack {
            Theme.surface.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let image = image {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: isLabel ? .fit : .fill)
                                .frame(maxWidth: .infinity)
                                .frame(height: isLabel ? 126 : 132)
                                .background(Theme.pinkLight)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .clipped()
                                .padding(.bottom, 11)
                        }
                        Text(pageTitle)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundColor(Theme.ink)
                        Text(statusText)
                            .font(.system(size: 13))
                            .foregroundColor(Theme.sub)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 5)

                        if let r = currentResult {
                            ConfidencePanel(result: r, isLabel: isLabel) {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onRetake() }
                            }
                            .padding(.top, 10)
                        }

                        Text(densityText)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(Theme.pinkDark)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.pinkPale)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.1))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.top, 10)

                        FieldLabel("食物描述")
                            .padding(.top, 14).padding(.bottom, 6)

                        TextField("例如：番茄炒蛋 + 米饭，约 250g", text: $descriptionText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .themedInput()

                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel(isLabel ? "总热量 (kcal) · 自动" : "总热量 (kcal)")
                                TextField("例如：520", text: $caloriesText)
                                    .keyboardType(.decimalPad)
                                    .themedInput(enabled: !isLabel)
                                    .disabled(isLabel)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel(isLabel ? "实际摄入（\(labelUnit)）" : (manual ? "实际克重（g）" : "估算克重（g）"))
                                TextField("例如：350", text: $gramsText)
                                    .keyboardType(.decimalPad)
                                    .themedInput()
                            }
                        }
                        .padding(.top, 10)

                        if !isLabel {
                            CheckRow(title: "改克重时，热量按比例跟着变", isOn: sync, enabled: !analyzing, toggle: toggleSync)
                                .padding(.top, 10)
                        }

                        Text(previewText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Theme.label)
                            .lineSpacing(2)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.previewBg)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .padding(.top, 8)

                        FieldLabel("餐次").padding(.top, 14).padding(.bottom, 6)
                        Menu {
                            ForEach(Meal.allCases) { m in
                                Button(m.title) { meal = m }
                            }
                        } label: {
                            HStack {
                                Text(meal.title)
                                    .font(.system(size: 15))
                                    .foregroundColor(Theme.ink)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Theme.sub)
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 50)
                            .background(Theme.inputBg)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.4))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)

                        Text("确认后计入今日餐单，数值可先修改。")
                            .font(.system(size: 12.5))
                            .foregroundColor(Theme.textHint)
                            .padding(.top, 10).padding(.bottom, 6)
                    }
                    .padding(.horizontal, 20).padding(.top, 18)
                }
                .scrollDismissesKeyboard(.interactively)

                HStack(spacing: 8) {
                    Button("取消") { dismiss() }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(Theme.sub)
                        .padding(.horizontal, 8).frame(height: 50)
                        .buttonStyle(.plain)
                    Spacer(minLength: 0)
                    if !isLabel {
                        Button(action: reestimate) {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(analyzing ? "正在评估…" : "根据 AI 评估")
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1).minimumScaleFactor(0.82)
                            }
                            .foregroundColor(Theme.pinkDark)
                            .frame(width: 136, height: 50)
                            .background(Theme.pinkPale)
                            .overlay(RoundedRectangle(cornerRadius: 21).stroke(Theme.borderStrong, lineWidth: 1.2))
                            .clipShape(RoundedRectangle(cornerRadius: 21))
                        }
                        .buttonStyle(.plain)
                        .disabled(analyzing)
                    }
                    Button(action: save) {
                        Text("确认记录")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 126, height: 50)
                            .background(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .leading, endPoint: .trailing))
                            .clipShape(RoundedRectangle(cornerRadius: 21))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 14)
            }
            if analyzing {
                LoadingOverlay(title: image == nil ? "AI 正在评估" : "AI 正在重新评估",
                               subtitle: image == nil ? "仅发送文字描述，不上传照片。" : "将结合原图和你的描述重新估算。")
            }
        }
        .keyboardDoneToolbar()
        .interactiveDismissDisabled(analyzing)
        .alert(item: $alert) { info in
            Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了")))
        }
        .onChange(of: gramsText) { newValue in
            if isLabel {
                if let g = parseNumber(newValue), g > 0 {
                    let newText = plain(round1(fixedDensity * g / 100.0))
                    if caloriesText != newText { caloriesText = newText }
                } else if !caloriesText.isEmpty {
                    caloriesText = ""
                }
            } else if sync, let g = parseNumber(newValue), g > 0, refGrams > 0, refKcal > 0 {
                let newText = plain(round1(refKcal * g / refGrams))
                if caloriesText != newText { caloriesText = newText }
            }
        }
    }

    private func toggleSync() {
        if sync {
            sync = false
            return
        }
        guard let k = parseNumber(caloriesText), let g = parseNumber(gramsText), k >= 0, g > 0 else {
            alert = MessageAlert(title: "无法开启同步", message: "请先填写有效的热量和克重。")
            return
        }
        refGrams = g
        refKcal = k
        sync = true
    }

    private func reestimate() {
        if analyzing { return }
        let desc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else {
            alert = MessageAlert(title: "请填写食物描述", message: "可以补充食物名称、品牌、做法或实际克重。")
            return
        }
        guard let cfg = model.aiConfig() else {
            alert = MessageAlert(title: "尚未配置 AI", message: "请先在设置中填写接口、模型和 API Key。")
            return
        }
        hideKeyboard()
        analyzing = true
        let withPhoto = image != nil
        Task {
            do {
                let nr: AIFoodResult
                if let img = image {
                    nr = try await AiClient.analyzeWithDescription(cfg: cfg, image: img, description: desc)
                } else {
                    nr = try await AiClient.analyzeByDescription(cfg: cfg, description: desc)
                }
                let total = round1(nr.kcalPer100g * nr.grams / 100.0)
                await MainActor.run {
                    sync = false
                    currentResult = nr
                    recordSource = withPhoto ? .aiEstimate : .aiText
                    estimateDetail = withPhoto ? "结合原图与用户描述重估" : "用户描述后仅文字重估"
                    refGrams = nr.grams
                    refKcal = total
                    gramsText = plain(nr.grams)
                    caloriesText = plain(total)
                    let note = nr.note.trimmingCharacters(in: .whitespacesAndNewlines)
                    statusText = (withPhoto ? "已结合原图和描述重新估算。" : "已按描述估算。")
                        + (note.isEmpty ? "" : "\n“\(note)”") + "\n数值仍可修改。"
                    analyzing = false
                }
            } catch {
                await MainActor.run {
                    analyzing = false
                    alert = MessageAlert(title: "AI 评估失败", message: error.localizedDescription)
                }
            }
        }
    }

    private func save() {
        let desc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else {
            alert = MessageAlert(title: "请填写食物描述", message: "写下这是什麼食物，或补充份量信息。")
            return
        }
        guard let grams = parseNumber(gramsText), grams > 0, grams <= 100000 else {
            alert = MessageAlert(title: "克重无效", message: isLabel ? "请填写大于 0 的实际摄入量。" : "请填写大于 0 的克重。")
            return
        }
        let calories: Double
        if isLabel {
            calories = round1(fixedDensity * grams / 100.0)
        } else {
            guard let k = parseNumber(caloriesText), k >= 0, k <= 20000 else {
                alert = MessageAlert(title: "热量无效", message: "请填写 0–20000 之间的热量。")
                return
            }
            calories = k
        }
        var rec = FoodRecord(date: dateKey, meal: meal, name: desc, calories: calories, grams: grams,
                             kcalPer100g: isLabel ? fixedDensity : calories * 100.0 / grams,
                             densityUnit: isLabel ? labelUnit : "g", source: recordSource,
                             sourceDetail: isLabel ? (ai?.labelSummary ?? "") : estimateDetail,
                             note: currentResult?.note ?? "", thumb: "", createdAt: Date())
        if let img = image { rec.thumb = model.saveThumbnail(img, id: rec.id) }
        model.addFood(rec)
        dismiss()
    }
}

// MARK: - Edit existing food

struct EditFoodView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let record: FoodRecord

    @State private var descriptionText: String
    @State private var caloriesText: String
    @State private var gramsText: String
    @State private var meal: Meal
    @State private var sync: Bool = false
    @State private var refGrams: Double = 0
    @State private var refKcal: Double = 0
    @State private var alert: MessageAlert?
    @State private var analyzing: Bool = false
    @State private var evaluatedResult: AIFoodResult?
    @State private var evaluationNote: String = ""

    private var isLabel: Bool { record.source == .label }
    private var unit: String { record.densityUnit == "mL" ? "mL" : "g" }
    private var effectiveSource: FoodSource { evaluatedResult == nil ? record.source : .aiText }

    init(record: FoodRecord) {
        self.record = record
        _descriptionText = State(initialValue: record.name)
        _caloriesText = State(initialValue: plain(record.calories))
        _gramsText = State(initialValue: plain(record.grams))
        _meal = State(initialValue: record.meal)
    }

    private var densityText: String {
        if isLabel { return "热量密度：\(fmt1(record.kcalPer100g)) kcal/100\(unit) · 营养标签" }
        guard let k = parseNumber(caloriesText), let g = parseNumber(gramsText), k >= 0, g > 0 else {
            return "热量密度：填好热量和克重后自动折算"
        }
        let approx = (effectiveSource == .aiEstimate || effectiveSource == .aiText) ? "约 " : ""
        return "热量密度：\(approx)\(fmt1(k * 100.0 / g)) kcal/100g · \(effectiveSource.longLabel)"
    }

    private var previewText: String {
        if isLabel {
            guard let g = parseNumber(gramsText), g > 0 else { return "请输入实际摄入量，热量会按标签密度自动计算。" }
            let total = round1(record.kcalPer100g * g / 100.0)
            return "标签换算：\(fmt1(record.kcalPer100g)) kcal/100\(unit) × \(plain(g))\(unit) ÷ 100 = \(fmt1(total)) kcal"
        }
        if sync, let g = parseNumber(gramsText), g > 0, refGrams > 0, refKcal > 0 {
            let density = refKcal * 100.0 / refGrams
            let total = refKcal * g / refGrams
            return "按密度换算：\(fmt1(density)) kcal/100g × \(plain(g))g ÷ 100 = \(fmt1(total)) kcal"
        }
        return "未开启同步：仅修改重量。"
    }

    var body: some View {
        ZStack {
            Theme.surface.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("修改食物记录")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundColor(Theme.ink)
                        Text(isLabel ? "标签记录：修改摄入量后自动换算热量。" : "保存后更新原记录，不新增条目。")
                            .font(.system(size: 13))
                            .foregroundColor(Theme.sub)
                            .padding(.top, 5)
                        Text(densityText)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundColor(Theme.pinkDark)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.pinkPale)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.1))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.top, 10)

                        FieldLabel("食物描述").padding(.top, 14).padding(.bottom, 6)
                        TextField("食物描述", text: $descriptionText).themedInput()
                        if !isLabel {
                            Text("修改名称或重量可直接改这里，例如：米饭 150克；改完点底部「根据 AI 评估」。")
                                .font(.system(size: 12)).foregroundColor(Theme.textHint).lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                        }

                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel(isLabel ? "总热量 (kcal) · 自动" : "总热量 (kcal)")
                                TextField("例如：520", text: $caloriesText)
                                    .keyboardType(.decimalPad)
                                    .themedInput(enabled: !isLabel)
                                    .disabled(isLabel)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel(isLabel ? "实际摄入（\(unit)）" : "实际克重（g）")
                                TextField("例如：350", text: $gramsText)
                                    .keyboardType(.decimalPad)
                                    .themedInput()
                            }
                        }
                        .padding(.top, 10)

                        if !isLabel {
                            CheckRow(title: "改克重时，热量按比例跟着变", isOn: sync, toggle: toggleSync)
                                .padding(.top, 10)
                        }
                        Text(previewText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Theme.label)
                            .lineSpacing(2)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.previewBg)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .padding(.top, 8)
                        if !evaluationNote.isEmpty {
                            Text(evaluationNote)
                                .font(.system(size: 12.5, weight: .medium)).foregroundColor(Theme.pinkDark)
                                .lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                        }

                        FieldLabel("餐次").padding(.top, 14).padding(.bottom, 6)
                        Menu {
                            ForEach(Meal.allCases) { m in Button(m.title) { meal = m } }
                        } label: {
                            HStack {
                                Text(meal.title).font(.system(size: 15)).foregroundColor(Theme.ink)
                                Spacer()
                                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.sub)
                            }
                            .padding(.horizontal, 14).frame(height: 50)
                            .background(Theme.inputBg)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.4))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        Text("保存后同步更新今日汇总。")
                            .font(.system(size: 12.5)).foregroundColor(Theme.textHint)
                            .padding(.top, 10).padding(.bottom, 6)
                    }
                    .padding(.horizontal, 20).padding(.top, 18)
                }
                .scrollDismissesKeyboard(.interactively)
                HStack(spacing: 8) {
                    Button("取消") { dismiss() }
                        .font(.system(size: 15, weight: .medium)).foregroundColor(Theme.sub)
                        .padding(.horizontal, 8).frame(height: 50).buttonStyle(.plain)
                    Spacer(minLength: 0)
                    if !isLabel {
                        Button(action: evaluateWithAI) {
                            HStack(spacing: 5) {
                                if analyzing {
                                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: Theme.pinkDark)).scaleEffect(0.75)
                                } else {
                                    Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold))
                                }
                                Text(analyzing ? "正在评估…" : "根据 AI 评估")
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1).minimumScaleFactor(0.82)
                            }
                            .foregroundColor(Theme.pinkDark)
                            .frame(width: 136, height: 50)
                            .background(Theme.pinkPale)
                            .overlay(RoundedRectangle(cornerRadius: 21).stroke(Theme.borderStrong, lineWidth: 1.2))
                            .clipShape(RoundedRectangle(cornerRadius: 21))
                        }
                        .buttonStyle(.plain)
                        .disabled(analyzing)
                    }
                    Button(action: save) {
                        Text("保存修改").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                            .frame(width: 126, height: 50)
                            .background(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .leading, endPoint: .trailing))
                            .clipShape(RoundedRectangle(cornerRadius: 21))
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 14)
            }
            if analyzing {
                LoadingOverlay(title: "AI 正在评估", subtitle: "仅发送修改后的文字描述，不会上传照片。")
            }
        }
        .keyboardDoneToolbar()
        .interactiveDismissDisabled(analyzing)
        .alert(item: $alert) { info in Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了"))) }
        .onChange(of: gramsText) { newValue in
            if isLabel {
                if let g = parseNumber(newValue), g > 0 {
                    let text = plain(round1(record.kcalPer100g * g / 100.0))
                    if caloriesText != text { caloriesText = text }
                } else if !caloriesText.isEmpty { caloriesText = "" }
            } else if sync, let g = parseNumber(newValue), g > 0, refGrams > 0, refKcal > 0 {
                let text = plain(round1(refKcal * g / refGrams))
                if caloriesText != text { caloriesText = text }
            }
        }
    }

    private func evaluateWithAI() {
        guard !analyzing else { return }
        let desc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else {
            alert = MessageAlert(title: "请填写食物描述", message: "可以写上食物名称、做法，以及实际吃了多少克。")
            return
        }
        guard let cfg = model.aiConfig() else {
            alert = MessageAlert(title: "尚未配置 AI", message: "请先在设置中填写接口、模型和 API Key，或继续手动修改热量。")
            return
        }
        hideKeyboard()
        analyzing = true
        Task {
            do {
                let result = try await AiClient.analyzeByDescription(cfg: cfg, description: desc)
                await MainActor.run {
                    let kcal = round1(result.kcalPer100g * result.grams / 100.0)
                    caloriesText = plain(kcal)
                    gramsText = plain(result.grams)
                    refGrams = result.grams
                    refKcal = kcal
                    sync = true
                    evaluatedResult = result
                    evaluationNote = "AI 已按新描述估算：约 \(plain(result.grams))g、\(plain(kcal)) kcal。保存前仍可手动微调。"
                    analyzing = false
                }
            } catch {
                await MainActor.run {
                    analyzing = false
                    alert = MessageAlert(title: "AI 评估失败", message: error.localizedDescription)
                }
            }
        }
    }

    private func toggleSync() {
        if sync { sync = false; return }
        guard let k = parseNumber(caloriesText), let g = parseNumber(gramsText), k >= 0, g > 0 else {
            alert = MessageAlert(title: "无法开启同步", message: "请先填写有效的热量和克重。")
            return
        }
        refGrams = g
        refKcal = k
        sync = true
    }

    private func save() {
        let desc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else { alert = MessageAlert(title: "请填写食物描述", message: "食物描述不能为空。"); return }
        guard let grams = parseNumber(gramsText), grams > 0, grams <= 100000 else {
            alert = MessageAlert(title: "克重无效", message: "请填写大于 0 的克重。")
            return
        }
        let calories: Double
        if isLabel {
            calories = round1(record.kcalPer100g * grams / 100.0)
        } else {
            guard let k = parseNumber(caloriesText), k >= 0, k <= 20000 else {
                alert = MessageAlert(title: "热量无效", message: "请填写 0–20000 之间的热量。")
                return
            }
            calories = k
        }
        var updated = record
        updated.name = desc
        updated.meal = meal
        updated.grams = grams
        updated.calories = calories
        if isLabel {
            updated.densityUnit = unit
        } else {
            updated.kcalPer100g = calories * 100.0 / grams
            updated.densityUnit = "g"
        }
        if let result = evaluatedResult, !isLabel {
            updated.source = .aiText
            updated.sourceDetail = "修改描述后按文字重新估算"
            updated.note = result.note
        }
        model.updateFood(updated)
        dismiss()
    }
}

// MARK: - Nutrition label portion first

struct LabelPortionView: View {
    @Environment(\.dismiss) private var dismiss
    let ai: AIFoodResult
    let onRetake: () -> Void
    let onConfirm: (Double) -> Void
    @State private var amountText: String = ""
    @State private var alert: MessageAlert?

    private var unit: String { ai.densityUnit == "mL" ? "mL" : "g" }
    private var hint: String {
        if ai.servingSize.isFinite && ai.servingSize > 0 {
            return "标签每份 \(plain(ai.servingSize))\(ai.densityUnit)，可按实际摄入修改。\n点「跳过」不会计入今天。"
        }
        return "不知道吃了多少可点「跳过」，本次不会计入今天。"
    }

    var body: some View {
        ZStack {
            Theme.surface.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("实际吃了多少？")
                            .font(.system(size: 21, weight: .bold)).foregroundColor(Theme.ink)
                        Text("已读取「\(ai.foodName)」的营养标签，请填写实际摄入量。")
                            .font(.system(size: 13.5)).foregroundColor(Theme.sub)
                            .padding(.top, 6)

                        ConfidencePanel(result: ai, isLabel: true) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onRetake() }
                        }
                        .padding(.top, 10)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("营养标签热量密度")
                                .font(.system(size: 14, weight: .medium)).foregroundColor(Theme.pinkDark)
                            Text("每100\(unit) \(fmt1(ai.kcalPer100g)) kcal")
                                .font(.system(size: 14, weight: .medium)).foregroundColor(Theme.pinkDark)
                            Text(ai.labelSummary)
                                .font(.system(size: 13)).foregroundColor(Theme.pinkDark)
                        }
                        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.pinkPale)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.2))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .padding(.top, 12)

                        FieldLabel("实际摄入量（\(unit)）").padding(.top, 14).padding(.bottom, 6)
                        HStack {
                            TextField("例如 \(ai.servingSize.isFinite && ai.servingSize > 0 ? plain(ai.servingSize) : "30")", text: $amountText)
                                .keyboardType(.decimalPad)
                                .themedInput()
                            Text(unit).font(.system(size: 16, weight: .bold)).foregroundColor(Theme.pinkDark)
                                .padding(.leading, 2)
                        }
                        Text(hint)
                            .font(.system(size: 12.5)).foregroundColor(Theme.textHint)
                            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 11)
                    }
                    .padding(.horizontal, 20).padding(.top, 18)
                }
                .scrollDismissesKeyboard(.interactively)
                HStack(spacing: 6) {
                    Spacer()
                    Button("跳过") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .medium)).foregroundColor(Theme.sub)
                    .padding(.horizontal, 18).frame(height: 50).buttonStyle(.plain)
                    Button(action: calculate) {
                        Text("计算热量").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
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
    }

    private func calculate() {
        guard let amount = parseNumber(amountText), amount > 0 else {
            alert = MessageAlert(title: "请输入实际摄入量", message: "填写大于 0 的\(unit)数。")
            return
        }
        guard amount <= 100000 else {
            alert = MessageAlert(title: "输入量过大", message: "请检查单位。")
            return
        }
        hideKeyboard()
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { onConfirm(amount) }
    }
}
