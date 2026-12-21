import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let editing: Bool

    @State private var sexRaw: Int = 0
    @State private var ageText: String = ""
    @State private var heightText: String = ""
    @State private var weightText: String = ""
    @State private var targetText: String = ""
    @State private var activityLevel: Int = 0
    @State private var loaded: Bool = false
    @State private var alert: MessageAlert?

    private var sexLabel: String {
        switch sexRaw {
        case 1: return "女"
        case 2: return "男"
        case 3: return "其他/不便透露"
        default: return "请选择"
        }
    }
    private var activityLabel: String {
        if activityLevel >= 1 && activityLevel <= 5 { return HealthProfile.activityName(activityLevel) }
        return "请选择活动水平"
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(editing ? "修改健康档案" : "健康档案")
                            .font(.system(size: 24, weight: .bold)).foregroundColor(Theme.ink)
                        Text("仅保存在本机，用于推荐每日热量和记录体重。")
                            .font(.system(size: 13)).foregroundColor(Theme.sub).padding(.top, 6)

                        FieldLabel("性别").padding(.top, 16).padding(.bottom, 6)
                        Menu {
                            Button("女") { sexRaw = 1 }
                            Button("男") { sexRaw = 2 }
                            Button("其他/不便透露（按平均）") { sexRaw = 3 }
                        } label: {
                            selectionBox(sexLabel, muted: sexRaw == 0)
                        }
                        .buttonStyle(.plain)

                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel("年龄（岁）")
                                TextField("例如：28", text: $ageText).keyboardType(.numberPad).themedInput()
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel("身高（cm）")
                                TextField("例如：170", text: $heightText).keyboardType(.decimalPad).themedInput()
                            }
                        }
                        .padding(.top, 14)

                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel("当前体重（kg）")
                                TextField("例如：60", text: $weightText).keyboardType(.decimalPad).themedInput()
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                FieldLabel("目标体重（kg，可选）")
                                TextField("想达到多少 kg", text: $targetText).keyboardType(.decimalPad).themedInput()
                            }
                        }
                        .padding(.top, 14)

                        FieldLabel("日常活动水平").padding(.top, 14).padding(.bottom, 6)
                        Menu {
                            ForEach(HealthProfile.activityChoices.indices, id: \.self) { idx in
                                let item = HealthProfile.activityChoices[idx]
                                Button(item.name) { activityLevel = item.level }
                            }
                        } label: {
                            selectionBox(activityLabel, muted: activityLevel == 0)
                        }
                        .buttonStyle(.plain)

                        Text("推荐热量基于 Mifflin‑St Jeor 公式估算，仅供参考，不构成医疗建议。")
                            .font(.system(size: 11.5)).foregroundColor(Theme.textHint)
                            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14)
                    }
                    .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 14)
                }
                .scrollDismissesKeyboard(.interactively)

                HStack(spacing: 6) {
                    Spacer()
                    if editing {
                        Button("取消") { dismiss() }
                            .font(.system(size: 15, weight: .medium)).foregroundColor(Theme.sub)
                            .padding(.horizontal, 18).frame(height: 50).buttonStyle(.plain)
                    }
                    Button(action: save) {
                        Text(editing ? "保存档案" : "保存并开始")
                            .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                            .frame(width: editing ? 126 : 190, height: 50)
                            .background(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .leading, endPoint: .trailing))
                            .clipShape(RoundedRectangle(cornerRadius: 21))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18).padding(.top, 9).padding(.bottom, 14)
            }
        }
        .keyboardDoneToolbar()
        .interactiveDismissDisabled(!editing)
        .alert(item: $alert) { info in Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了"))) }
        .onAppear(perform: prefill)
    }

    private func selectionBox(_ text: String, muted: Bool) -> some View {
        HStack {
            Text(text).font(.system(size: 15)).foregroundColor(muted ? Theme.hint : Theme.ink).lineLimit(1)
            Spacer()
            Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.sub)
        }
        .padding(.horizontal, 14).frame(height: 52)
        .background(Theme.inputBg)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.4))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func prefill() {
        guard !loaded else { return }
        loaded = true
        guard editing, let p = model.profile else {
            weightText = ""
            return
        }
        sexRaw = p.sex.rawValue
        ageText = String(p.currentAge)
        heightText = plain(p.heightCm)
        weightText = plain(model.currentWeightKg)
        targetText = p.targetWeightKg.map { plain($0) } ?? ""
        activityLevel = p.activityLevel
    }

    private func save() {
        guard let sex = Sex(rawValue: sexRaw) else {
            alert = MessageAlert(title: "请选择性别", message: "用于基础代谢估算。")
            return
        }
        guard let age = parseNumber(ageText), age >= 10, age <= 120, abs(age - age.rounded()) < 0.001 else {
            alert = MessageAlert(title: "年龄无效", message: "请填写 10–120 之间的整数年龄。")
            return
        }
        guard let height = parseNumber(heightText), height >= 100, height <= 250 else {
            alert = MessageAlert(title: "身高无效", message: "请填写 100–250 cm 之间的身高。")
            return
        }
        guard let weight = parseNumber(weightText), weight >= 20, weight <= 400 else {
            alert = MessageAlert(title: "体重无效", message: "请填写 20–400 kg 之间的体重。")
            return
        }
        guard activityLevel >= 1 && activityLevel <= 5 else {
            alert = MessageAlert(title: "请选择活动水平", message: "选择最接近日常情况的一项。")
            return
        }
        var target: Double?
        if !targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let t = parseNumber(targetText), t >= 20, t <= 400 else {
                alert = MessageAlert(title: "目标体重无效", message: "请填写 20–400 kg，或留空。")
                return
            }
            target = t
        }
        hideKeyboard()
        model.saveProfile(sex: sex, age: Int(age.rounded()), heightCm: height, startWeightKg: weight,
                          activityLevel: activityLevel, targetWeightKg: target, hasTarget: target != nil)
        if editing { dismiss() }
    }
}
