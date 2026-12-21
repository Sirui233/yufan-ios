import SwiftUI

struct WeightEntryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var weightText: String
    @State private var alert: MessageAlert?

    init(prefill: Double, date: Date) {
        _date = State(initialValue: date)
        _weightText = State(initialValue: plain(prefill))
    }

    var body: some View {
        ZStack {
            Theme.surface.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text("记录体重")
                    .font(.system(size: 21, weight: .bold)).foregroundColor(Theme.ink)
                Text("可记录今天或补记过去日期；同一天再次保存会更新。")
                    .font(.system(size: 13)).foregroundColor(Theme.sub).padding(.top, 6)

                FieldLabel("记录日期").padding(.top, 16).padding(.bottom, 6)
                DatePicker("", selection: $date, in: ...Date(), displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .background(Theme.inputBg)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.4))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                FieldLabel("体重（kg）").padding(.top, 14).padding(.bottom, 6)
                TextField("例如：60.5", text: $weightText)
                    .keyboardType(.decimalPad)
                    .themedInput()
                Text("建议在相近时间称重。")
                    .font(.system(size: 12)).foregroundColor(Theme.textHint).padding(.top, 10)
                Spacer(minLength: 12)
                PrimaryButton(title: "保存体重", action: save)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
        }
        .keyboardDoneToolbar()
        .alert(item: $alert) { info in Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了"))) }
    }

    private func save() {
        guard let w = parseNumber(weightText), w >= 20, w <= 400 else {
            alert = MessageAlert(title: "体重无效", message: "请填写 20–400 kg 之间的体重。")
            return
        }
        hideKeyboard()
        model.saveWeight(date: DayKey.string(date), weightKg: w)
        dismiss()
    }
}

struct TargetWeightView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var targetText: String
    @State private var alert: MessageAlert?

    init(prefill: Double) {
        _targetText = State(initialValue: plain(prefill))
    }

    var body: some View {
        ZStack {
            Theme.surface.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text("设定目标体重")
                    .font(.system(size: 21, weight: .bold)).foregroundColor(Theme.ink)
                Text("目标低于当前体重时按减重方向推荐，高于时按增重方向推荐。")
                    .font(.system(size: 13)).foregroundColor(Theme.sub).padding(.top, 6)
                    .fixedSize(horizontal: false, vertical: true)
                FieldLabel("目标体重（kg）").padding(.top, 16).padding(.bottom, 6)
                TextField("例如：60", text: $targetText)
                    .keyboardType(.decimalPad)
                    .themedInput()
                Text("当前体重 \(fmt1(model.currentWeightKg)) kg。")
                    .font(.system(size: 12)).foregroundColor(Theme.textHint).padding(.top, 10)
                Spacer(minLength: 12)
                PrimaryButton(title: "保存目标", action: save)
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 16)
        }
        .keyboardDoneToolbar()
        .alert(item: $alert) { info in Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了"))) }
    }

    private func save() {
        guard let t = parseNumber(targetText), t >= 20, t <= 400 else {
            alert = MessageAlert(title: "目标无效", message: "请填写 20–400 kg 之间的目标体重。")
            return
        }
        hideKeyboard()
        model.setTargetWeight(t)
        dismiss()
    }
}
