import SwiftUI
import PhotosUI
import UIKit

private struct HomeAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var goSettings: Bool = false
}

private struct HomeDialog: Identifiable {
    let id = UUID()
    enum Kind {
        case food(ai: AIFoodResult?, image: UIImage?, meal: Meal, known: Double?)
        case labelPortion(ai: AIFoodResult, image: UIImage?, meal: Meal)
        case exercise
    }
    let kind: Kind
}

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var selectedTab: AppTab

    @State private var activeDialog: HomeDialog?
    @State private var editingFood: FoodRecord?
    @State private var showCamera = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var analyzing = false
    @State private var loadingTitle = "正在识别食物"
    @State private var loadingSubtitle = "估算热量与克重"
    @State private var alertInfo: HomeAlert?
    @State private var toast: String?
    @State private var selectedDay: Date = Calendar.current.startOfDay(for: Date())
    @State private var showCalendarPicker: Bool = false

    private var calendar: Calendar { Calendar.current }
    private var todayStart: Date { calendar.startOfDay(for: Date()) }
    private var isSelectedToday: Bool { calendar.isDate(selectedDay, inSameDayAs: Date()) }
    private var selectedKey: String { DayKey.string(selectedDay) }
    private var selectedFoods: [FoodRecord] { model.foods(on: selectedKey) }
    private var selectedExercises: [ExerciseRecord] { model.exercises(on: selectedKey) }
    private var consumed: Double { model.consumed(on: selectedKey) }
    private var exerciseCredit: Double { model.exerciseCredit(on: selectedKey) }
    private var exerciseBurned: Double { model.exerciseBurned(on: selectedKey) }
    private var allowance: Double { model.allowance(on: selectedKey) }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        overviewSection
                        diarySection
                    }
                    .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)
                quickBar
            }
            if analyzing { LoadingOverlay(title: loadingTitle, subtitle: loadingSubtitle) }
            if let toast = toast {
                VStack { Spacer(); ShortToast(text: toast) }.padding(.bottom, 72)
            }
        }
        .sheet(item: $activeDialog) { item in
            switch item.kind {
            case .food(let ai, let image, let meal, let known):
                FoodConfirmView(ai: ai, image: image, defaultMeal: meal, knownAmount: known, dateKey: selectedKey, onRetake: {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { showCamera = true }
                }).environmentObject(model)
            case .labelPortion(let ai, let image, let meal):
                LabelPortionView(ai: ai, onRetake: {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { showCamera = true }
                }, onConfirm: { amount in
                    activeDialog = HomeDialog(kind: .food(ai: ai, image: image, meal: meal, known: amount))
                }).environmentObject(model)
            case .exercise:
                ExerciseDialogView(dateKey: selectedKey).environmentObject(model)
            }
        }
        .sheet(item: $editingFood) { rec in
            EditFoodView(record: rec).environmentObject(model)
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker(onPicked: { image in handleChosenImage(image) })
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showCalendarPicker) {
            calendarPickerSheet
        }
        .alert(item: $alertInfo) { info in
            if info.goSettings {
                return Alert(title: Text(info.title), message: Text(info.message),
                             primaryButton: .default(Text("去设置")) { selectedTab = .settings },
                             secondaryButton: .cancel(Text("取消")))
            }
            return Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了")))
        }
        .onChange(of: selectedPhoto) { item in
            guard let item = item else { return }
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                        await MainActor.run {
                            selectedPhoto = nil
                            alertInfo = HomeAlert(title: "图片读取失败", message: "请换一张图片重试。")
                        }
                        return
                    }
                    await MainActor.run {
                        selectedPhoto = nil
                        handleChosenImage(image)
                    }
                } catch {
                    await MainActor.run {
                        selectedPhoto = nil
                        alertInfo = HomeAlert(title: "图片读取失败", message: "请换一张图片重试。")
                    }
                }
            }
        }
    }

    // MARK: Header / summary

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            weekStrip.padding(.top, 15)
            summaryCard.padding(.top, 13)
            if model.pendingAiCount > 0 {
                Button(action: { model.processPendingAi() }) {
                    Text(model.pendingAiBannerText())
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.pinkDark)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Theme.pinkPale)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.borderStrong, lineWidth: 1.2))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }
            photoActions.padding(.top, 15)
            manualLink
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 28)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > 52, abs(dx) > abs(dy) * 1.35 else { return }
                    // Match Mint: swipe left for the previous day, swipe right to come forward.
                    moveDay(by: dx < 0 ? -1 : 1)
                }
        )
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(rgb: 0xFFD6E7), Color(rgb: 0xFFBCD7)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "fish.fill").font(.system(size: 23, weight: .medium)).foregroundColor(Color(rgb: 0xFF5C9A))
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text("鱼饭").font(.system(size: 27, weight: .bold)).foregroundColor(Theme.ink)
                Text(DayKey.todayHeader()).font(.system(size: 12.5, weight: .medium)).foregroundColor(Theme.sub)
            }
            Spacer()
            Button(action: { showCalendarPicker = true }) {
                HStack(spacing: 4) {
                    Text(selectedDateLabel)
                        .font(.system(size: 13, weight: .bold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundColor(Theme.pinkDark)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Theme.pinkLight).clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("选择日期，当前为 \(selectedDateLabel)")
        }
    }

    private var calendarPickerSheet: some View {
        let earliest = calendar.date(byAdding: .year, value: -10, to: todayStart) ?? todayStart
        return VStack(spacing: 0) {
            HStack {
                Text("选择日期").font(.system(size: 19, weight: .bold)).foregroundColor(Theme.ink)
                Spacer()
                Button("完成") { showCalendarPicker = false }
                    .font(.system(size: 15, weight: .bold)).foregroundColor(Theme.pinkDark)
                    .padding(.horizontal, 8).frame(height: 38).buttonStyle(.plain)
            }
            .padding(.bottom, 4)
            DatePicker("选择日期",
                       selection: Binding(
                        get: { selectedDay },
                        set: { day in
                            chooseDay(day)
                            showCalendarPicker = false
                        }
                       ),
                       in: earliest...todayStart,
                       displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(Theme.pinkDark)
                .padding(.horizontal, 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 8)
        .background(Theme.surface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var selectedDateLabel: String {
        let c = calendar.dateComponents([.month, .day], from: selectedDay)
        return "\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    private var mondayOfSelectedWeek: Date {
        let weekday = calendar.component(.weekday, from: selectedDay) // Sunday = 1, Monday = 2
        let daysFromMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysFromMonday, to: calendar.startOfDay(for: selectedDay)) ?? selectedDay
    }

    private var weekStrip: some View {
        let symbols = ["一", "二", "三", "四", "五", "六", "日"]
        let monday = mondayOfSelectedWeek
        return HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: monday) ?? monday
                let selected = calendar.isDate(day, inSameDayAs: selectedDay)
                let isToday = calendar.isDate(day, inSameDayAs: Date())
                let isFuture = calendar.startOfDay(for: day) > todayStart
                Button(action: { chooseDay(day) }) {
                    VStack(spacing: 4) {
                        Text(symbols[offset])
                            .font(.system(size: 15, weight: selected ? .bold : .medium))
                            .foregroundColor(selected ? .white : (isFuture ? Theme.emptyText : Theme.sub))
                        Circle()
                            .fill(selected ? Color.white : (isToday ? Theme.pink : Color.clear))
                            .frame(width: 4.5, height: 4.5)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(selected ? AnyShapeStyle(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color.clear))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isFuture)
                .accessibilityLabel(accessibilityDayLabel(day))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
    }

    private func accessibilityDayLabel(_ date: Date) -> String {
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    private func chooseDay(_ date: Date) {
        let start = calendar.startOfDay(for: date)
        guard start <= todayStart else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            selectedDay = start
        }
    }

    private func moveDay(by delta: Int) {
        guard let candidate = calendar.date(byAdding: .day, value: delta, to: selectedDay) else { return }
        chooseDay(candidate)
    }

    private var summaryCard: some View {
        let recommended = model.dailyTarget
        let remaining = allowance - consumed
        return HStack(alignment: .center, spacing: 4) {
            summarySide(label: "饮食摄入", value: consumed)
            summaryRing(remaining: remaining, recommended: recommended, total: allowance)
            summarySide(label: "运动消耗", value: exerciseBurned)
        }
        .padding(.horizontal, 12).padding(.vertical, 17)
        .frame(maxWidth: .infinity)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: Color.black.opacity(0.07), radius: 8, x: 0, y: 4)
    }

    private func summarySide(label: String, value: Double) -> some View {
        VStack(spacing: 5) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.sub)
                .lineLimit(1)
            Text(String(Int(max(0, value).rounded())))
                .font(.system(size: 30, weight: .bold))
                .foregroundColor(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.62)
            Text("千卡")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.textHint)
        }
        .frame(maxWidth: .infinity)
    }

    private func summaryRing(remaining: Double, recommended: Double, total: Double) -> some View {
        let size: CGFloat = 154
        let fraction: Double = total > 0 ? max(0, min(1, consumed / total)) : 0
        let over = remaining < 0
        return ZStack {
            Circle()
                .stroke(Theme.pinkLight, style: StrokeStyle(lineWidth: 11, lineCap: .round))
            Circle()
                .trim(from: 0, to: CGFloat(fraction))
                .stroke(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 1) {
                Text(over ? "已超出 (千卡)" : "还可以吃 (千卡)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(over ? Theme.deleteRed : Theme.sub)
                    .lineLimit(1)
                Text(String(Int(abs(remaining).rounded())))
                    .font(.system(size: 38, weight: .bold))
                    .foregroundColor(over ? Theme.deleteRed : Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .frame(maxWidth: size - 34)
                Text("推荐预算 \(Int(max(0, recommended).rounded()))")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(Theme.textHint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .frame(maxWidth: size - 30)
            }
        }
        .frame(width: size, height: size)
    }

    private var photoActions: some View {
        HStack(spacing: 10) {
            Button(action: { openCameraForAI() }) {
                Text("拍照识热量")
                    .font(.system(size: 16.5, weight: .bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 56)
                    .background(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .leading, endPoint: .trailing))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Color.black.opacity(0.10), radius: 5, x: 0, y: 3)
            }.buttonStyle(.plain)

            PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                Text("相册")
                    .font(.system(size: 14.5, weight: .bold)).foregroundColor(Theme.pinkDark)
                    .frame(width: 102, height: 56)
                    .background(Theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.pinkLight, lineWidth: 1.6))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var manualLink: some View {
        Button(action: {
            activeDialog = HomeDialog(kind: .food(ai: nil, image: nil, meal: Meal.defaultForNow(), known: nil))
        }) {
            Text("手动添加一笔")
                .font(.system(size: 13.5, weight: .medium)).foregroundColor(Theme.sub)
                .frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 4)
        }.buttonStyle(.plain)
    }

    // MARK: Diary

    private var diarySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(isSelectedToday ? "今日餐单" : "当日餐单").font(.system(size: 20, weight: .bold)).foregroundColor(Theme.ink)
                Spacer()
                Text("共 \(selectedFoods.count + selectedExercises.count) 条")
                    .font(.system(size: 13, weight: .medium)).foregroundColor(Theme.sub)
            }
            .padding(.top, 10).padding(.bottom, 11)

            if selectedFoods.isEmpty && selectedExercises.isEmpty {
                Text("还没有记录，点下方 ＋ 添加")
                    .font(.system(size: 13)).foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 20)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.bottom, 12)
            }

            ForEach(DiaryGroup.allCases) { group in
                let items: [FoodRecord] = group.meals.flatMap { meal in selectedFoods.filter { $0.meal == meal } }
                if !items.isEmpty {
                    mealCard(group: group, items: items).padding(.bottom, 12)
                }
            }

            if !selectedExercises.isEmpty {
                exerciseCard
            }
        }
    }

    private func mealCard(group: DiaryGroup, items: [FoodRecord]) -> some View {
        let sum = items.reduce(0) { $0 + $1.calories }
        let low = roundTo10(allowance * group.lowShare)
        let high = roundTo10(allowance * group.highShare)
        let over = sum > Double(high)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(group.title).font(.system(size: 19, weight: .bold)).foregroundColor(Theme.ink)
                Text("建议 \(low)–\(high) kcal")
                    .font(.system(size: 11.5, weight: .medium)).foregroundColor(Theme.sub).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(sum.rounded())) kcal")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(over ? Theme.confLowTitle : Theme.pinkDark).lineLimit(1)
            }
            .padding(.bottom, 3)

            ForEach(items) { rec in
                SwipeToDeleteRow(onDelete: { model.removeFood(rec) }, onTap: { editingFood = rec }) {
                    foodRow(rec)
                }
            }
        }
        .padding(.leading, 16).padding(.trailing, 14).padding(.top, 14).padding(.bottom, 9)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.black.opacity(0.07), radius: 7, x: 0, y: 3)
    }

    private func foodRow(_ rec: FoodRecord) -> some View {
        HStack(spacing: 11) {
            Group {
                if let url = model.thumbnailURL(rec.thumb), let img = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Text(Icons.food(rec.name)).font(.system(size: 22))
                }
            }
            .frame(width: 46, height: 46)
            .background(Theme.pinkPale)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(rec.name).font(.system(size: 15.5, weight: .medium)).foregroundColor(Theme.ink).lineLimit(1)
                Text("约 \(plain(rec.grams)) \(rec.displayUnit)")
                    .font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                Text("\(Int(rec.calories.rounded())) kcal")
                    .font(.system(size: 14.5, weight: .medium)).foregroundColor(Theme.sub).lineLimit(1)
                Text("›").font(.system(size: 20)).foregroundColor(Theme.noteText)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var exerciseCard: some View {
        let total = exerciseCredit
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("运动").font(.system(size: 19, weight: .bold)).foregroundColor(Theme.ink)
                Spacer()
                Text("+\(Int(total.rounded())) kcal")
                    .font(.system(size: 16, weight: .bold)).foregroundColor(Theme.pinkDark)
            }
            .padding(.bottom, 3)
            ForEach(selectedExercises) { er in
                if er.isAppleWatchAuto {
                    exerciseRowContent(er)
                } else {
                    SwipeToDeleteRow(onDelete: { model.removeExercise(er) }) {
                        exerciseRowContent(er)
                    }
                }
            }
        }
        .padding(.leading, 16).padding(.trailing, 14).padding(.top, 14).padding(.bottom, 9)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.black.opacity(0.07), radius: 7, x: 0, y: 3)
    }

    private func exerciseRowContent(_ er: ExerciseRecord) -> some View {
        HStack(spacing: 11) {
            Text(er.isAppleWatchAuto ? "⌚️" : Icons.exercise(er.name)).font(.system(size: 22))
                .frame(width: 46, height: 46)
                .background(Theme.pinkPale)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(er.name).font(.system(size: 15.5, weight: .medium)).foregroundColor(Theme.ink).lineLimit(1)
                if er.isAppleWatchAuto {
                    Text("已消耗 \(Int(er.burnedKcal.rounded())) kcal")
                        .font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(1)
                } else {
                    Text("\(plain(er.minutes)) 分钟").font(.system(size: 12)).foregroundColor(Theme.sub)
                }
            }
            Spacer(minLength: 4)
            Text("+\(Int(ExerciseCalculator.creditFromBurned(er.burnedKcal).rounded())) kcal")
                .font(.system(size: 14.5, weight: .medium)).foregroundColor(Theme.pinkDark).lineLimit(1)
        }
        .padding(.vertical, 8)
    }

    private var quickBar: some View {
        HStack(spacing: 0) {
            quickButton("+ 早餐") { addFood(.breakfast) }
            quickButton("+ 午餐") { addFood(.lunch) }
            quickButton("+ 晚餐") { addFood(.dinner) }
            quickButton("+ 加餐") { addFood(.snack) }
            quickButton("+ 运动") { activeDialog = HomeDialog(kind: .exercise) }
        }
        .padding(.horizontal, 4)
        .frame(height: 57)
        .background(Theme.surface)
        .overlay(Rectangle().fill(Theme.borderSoft).frame(height: 1), alignment: .top)
        .shadow(color: Color.black.opacity(0.10), radius: 5, x: 0, y: -2)
    }

    private func quickButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .medium)).foregroundColor(Theme.pinkDark)
                .frame(maxWidth: .infinity).frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func addFood(_ group: DiaryGroup) {
        let meal: Meal
        switch group {
        case .breakfast: meal = .breakfast
        case .lunch: meal = .lunch
        case .dinner: meal = .dinner
        case .snack: meal = Meal.defaultSnackForNow()
        }
        activeDialog = HomeDialog(kind: .food(ai: nil, image: nil, meal: meal, known: nil))
    }

    // MARK: Camera / AI

    private func openCameraForAI() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            alertInfo = HomeAlert(title: "无法使用相机", message: "当前设备没有可用相机。")
            return
        }
        showCamera = true
    }

    private func handleChosenImage(_ image: UIImage) {
        guard let cfg = model.aiConfig() else {
            alertInfo = HomeAlert(title: "尚未配置 AI", message: "请先在设置中填写接口地址、模型名称和 API Key。", goSettings: true)
            return
        }
        hideKeyboard()
        analyzing = true
        loadingTitle = "正在识别食物"
        loadingSubtitle = "估算热量与克重"
        Task {
            do {
                let result = try await AiClient.analyze(cfg: cfg, image: image)
                await MainActor.run {
                    analyzing = false
                    presentResult(result, image: image)
                }
            } catch {
                await MainActor.run {
                    analyzing = false
                    alertInfo = HomeAlert(title: "识别失败", message: error.localizedDescription + "\n请检查接口、模型、API Key、余额和网络。", goSettings: true)
                }
            }
        }
    }

    private func presentResult(_ result: AIFoodResult, image: UIImage) {
        let meal = Meal.defaultForNow()
        if result.isLabel {
            activeDialog = HomeDialog(kind: .labelPortion(ai: result, image: image, meal: meal))
        } else {
            activeDialog = HomeDialog(kind: .food(ai: result, image: image, meal: meal, known: nil))
        }
    }
}
