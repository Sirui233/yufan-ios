import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("themeMode") private var themeMode: String = "system"

    @State private var autoTarget: Bool = false
    @State private var targetText: String = ""
    @State private var providerIndex: Int = 0
    @State private var baseUrl: String = ""
    @State private var modelName: String = ""
    @State private var keyInput: String = ""
    @State private var showKey: Bool = false
    @State private var providersReady: Bool = false
    @State private var widgetSyncEnabled: Bool = false
    @State private var widgetRepo: String = ""
    @State private var widgetToken: String = ""
    @State private var showWidgetToken: Bool = false

    @State private var balanceSummary: String = "查询中…"
    @State private var balanceDetail: String = "正在查询…"
    @State private var balanceLoading: Bool = false
    @State private var balanceSeq: Int = 0

    @State private var showEditProfile: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var showClearConfirm: Bool = false
    @State private var showClearMemoryConfirm: Bool = false
    @State private var alert: MessageAlert?
    @State private var toast: String?

    private var onboarded: Bool { model.isOnboarded }
    private var targetDesc: String {
        if autoTarget && onboarded { return "根据健康档案和当前体重自动计算，体重更新后自动重算。" }
        if onboarded { return "当前使用手动目标；可开启自动推荐。" }
        return "完成健康档案后自动推荐，也可手动填写。"
    }
    private var targetHint: String {
        if autoTarget, onboarded, let r = model.recommendation() {
            return "智能推荐 \(r.calories) kcal · \(r.direction)"
        }
        if onboarded { return "手动目标不随体重变化。" }
        return "可先手动填写，完成档案后会自动推荐。"
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("设置")
                        .font(.system(size: 27, weight: .bold)).foregroundColor(Theme.ink)
                    Text("外观、目标与数据")
                        .font(.system(size: 13, weight: .medium)).foregroundColor(Theme.sub)
                        .padding(.top, 4).padding(.bottom, 16)

                    appearanceCard.padding(.bottom, 14)
                    targetCard.padding(.bottom, 14)
                    if let p = model.profile { profileCard(p).padding(.bottom, 14) }
                    appleWatchCard.padding(.bottom, 14)
                    aiCard.padding(.bottom, 14)
                    widgetSyncCard.padding(.bottom, 14)

                    PrimaryButton(title: "保存设置", height: 56, fontSize: 17, action: saveSettings)
                        .padding(.top, 4).padding(.bottom, 16)

                    dataCard.padding(.bottom, 14)
                    aboutCard
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
            if let toast = toast {
                VStack {
                    Spacer()
                    ShortToast(text: toast)
                }
                .padding(.bottom, 8)
            }
        }
        .keyboardDoneToolbar()
        .onAppear {
            loadFromModel()
            refreshBalance()
        }
        .sheet(isPresented: $showEditProfile) {
            OnboardingView(editing: true).environmentObject(model)
        }
        .confirmationDialog("重新填写健康档案？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("重新填写", role: .destructive) { model.clearProfile() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除健康档案并重新填写；饮食、运动、体重记录和 API 设置保留。")
        }
        .confirmationDialog("清空全部记录？", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清空", role: .destructive) {
                model.clearAllData()
                showToast("记录已清空")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除全部饮食、运动和体重记录；健康档案与设置保留。此操作不可恢复。")
        }
        .confirmationDialog("清空同款食物记忆？", isPresented: $showClearMemoryConfirm, titleVisibility: .visible) {
            Button("清空记忆", role: .destructive) {
                model.clearFoodMemory()
                showToast("同款食物记忆已清空")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只清除本机记住的已确认同款食物（当前 \(FoodMemoryStore.shared.anchorCount) 种），之后同款会重新询问 AI；日记、健康档案与设置全部保留。")
        }
        .alert(item: $alert) { info in Alert(title: Text(info.title), message: Text(info.message), dismissButton: .default(Text("知道了"))) }
    }

    // MARK: Cards

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("外观模式").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
            Text("跟随系统，或固定浅色、深色。")
                .font(.system(size: 13.5)).foregroundColor(Theme.sub).padding(.top, 6)
            HStack(spacing: 8) {
                themeButton("system", "跟随系统")
                themeButton("light", "浅色")
                themeButton("dark", "深色")
            }
            .padding(.top, 12)
            Text(themeStatus).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.pinkDark).padding(.top, 9)
        }
        .cardSurface()
    }

    private var themeStatus: String {
        switch themeMode {
        case "dark": return "当前：固定深色"
        case "light": return "当前：固定浅色"
        default: return "当前：跟随系统"
        }
    }

    private func themeButton(_ value: String, _ title: String) -> some View {
        let selected = themeMode == value
        return Button(action: { themeMode = value }) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(selected ? .white : Theme.ink)
                .frame(maxWidth: .infinity).padding(.vertical, 13)
                .background(selected
                    ? AnyShapeStyle(LinearGradient(colors: [Theme.primaryStart, Theme.primaryEnd], startPoint: .leading, endPoint: .trailing))
                    : AnyShapeStyle(Theme.softBg))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(selected ? Color.clear : Theme.borderStrong, lineWidth: 1.3))
                .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private var targetCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("每日热量目标").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
            Text(targetDesc)
                .font(.system(size: 13.5)).foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            CheckRow(title: "自动推荐", isOn: autoTarget, enabled: onboarded) {
                autoTarget.toggle()
                if autoTarget, let r = model.recommendation() { targetText = String(r.calories) }
            }
            .padding(.top, 10)
            FieldLabel("每天的目标 (kcal)").padding(.top, 14).padding(.bottom, 6)
            HStack {
                TextField("例如 1800", text: $targetText)
                    .keyboardType(.decimalPad)
                    .themedInput(enabled: !(autoTarget && onboarded))
                    .disabled(autoTarget && onboarded)
                Text("kcal / 天")
                    .font(.system(size: 14, weight: .bold)).foregroundColor(Theme.pinkDark).padding(.leading, 8)
            }
            Text(targetHint)
                .font(.system(size: 12, weight: .medium)).foregroundColor(Theme.pinkDark).padding(.top, 8)
        }
        .cardSurface()
    }

    private func profileCard(_ p: HealthProfile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("健康档案").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
            Text("\(p.sexLabel) · \(p.currentAge) 岁 · \(fmt1(p.heightCm)) cm\n当前 \(fmt1(model.currentWeightKg)) kg · \(p.targetWeightKg.map { "目标 \(fmt1($0)) kg" } ?? "目标体重未设置")\n活动：\(p.activityLabel)")
                .font(.system(size: 13.5)).foregroundColor(Theme.sub).lineSpacing(3)
                .padding(.top, 7).padding(.bottom, 12)
            HStack(spacing: 9) {
                OutlineButton(title: "修改档案", height: 46, action: { showEditProfile = true })
                Button(action: { showResetConfirm = true }) {
                    Text("重新填写")
                        .font(.system(size: 13.5, weight: .medium)).foregroundColor(Theme.sub)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(Theme.inputBg)
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.borderSoft, lineWidth: 1.2))
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain)
            }
        }
        .cardSurface()
    }

    private var appleWatchCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Apple Watch").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
            Text("读取 Apple Watch 写入「健康」的今日活动能量，汇总成一条运动记录。只读活动能量，不读静息能量；数据只在本机处理。")
                .font(.system(size: 13.5)).foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            CheckRow(title: "同步 Apple Watch 活动消耗", isOn: model.appleWatchSyncEnabled) {
                model.setAppleWatchSync(!model.appleWatchSyncEnabled)
            }.padding(.top, 10)
            Text("状态：" + model.appleWatchStatus)
                .font(.system(size: 12, weight: .medium)).foregroundColor(Theme.pinkDark).padding(.top, 8)
            Text("首次开启会请求 Apple 健康读取权限，请允许读取「活动能量」。每次打开或回到鱼饭都会重新读取今天的消耗。")
                .font(.system(size: 12)).foregroundColor(Theme.textHint).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        }
        .cardSurface()
    }

    private var aiCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("AI 识图设置").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
            Text("选择支持识图的模型并填写 API Key。Key 仅保存在本机钥匙串。")
                .font(.system(size: 13.5)).foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)

            FieldLabel("模型服务商").padding(.top, 14).padding(.bottom, 6)
            Menu {
                ForEach(AIProvider.names.indices, id: \.self) { idx in
                    Button(AIProvider.names[idx]) {
                        providerIndex = idx
                        if idx < AIProvider.bases.count - 1 {
                            baseUrl = AIProvider.bases[idx]
                            modelName = AIProvider.models[idx]
                        }
                    }
                }
            } label: {
                HStack {
                    Text(AIProvider.names[min(max(providerIndex, 0), AIProvider.names.count - 1)])
                        .font(.system(size: 15)).foregroundColor(Theme.ink)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.sub)
                }
                .padding(.horizontal, 14).frame(height: 52)
                .background(Theme.inputBg)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.4))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain)

            FieldLabel("接口地址 Base URL").padding(.top, 14).padding(.bottom, 6)
            TextField("https://…/v1", text: $baseUrl)
                .textInputAutocapitalization(.never).autocorrectionDisabled().themedInput()
            FieldLabel("模型名称").padding(.top, 14).padding(.bottom, 6)
            TextField("例如：deepseek-flash", text: $modelName)
                .textInputAutocapitalization(.never).autocorrectionDisabled().themedInput()
            FieldLabel("API Key").padding(.top, 14).padding(.bottom, 6)
            if showKey {
                TextField("sk-…（只保存在本机）", text: $keyInput)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().themedInput()
            } else {
                SecureField("sk-…（只保存在本机）", text: $keyInput).themedInput()
            }
            CheckRow(title: "显示 API Key", isOn: showKey) { showKey.toggle() }.padding(.top, 8)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("当前模型余额").font(.system(size: 13.5, weight: .bold)).foregroundColor(Theme.pinkDark)
                    Spacer()
                    Button(action: { refreshBalance() }) {
                        Text(balanceLoading ? "查询中" : "刷新")
                            .font(.system(size: 12, weight: .medium)).foregroundColor(Theme.pinkDark)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(Theme.pinkLight).clipShape(Capsule())
                    }.buttonStyle(.plain).disabled(balanceLoading)
                }
                Text(balanceSummary).font(.system(size: 23, weight: .bold)).foregroundColor(Theme.ink).padding(.top, 7)
                Text(balanceDetail).font(.system(size: 12)).foregroundColor(Theme.sub).lineSpacing(2).padding(.top, 3)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Theme.softBg)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border, lineWidth: 1.2))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .padding(.top, 12)

            Text("DeepSeek 请使用 deepseek-flash。其他服务商需选择或填写支持图片输入的模型，纯文字模型无法识图。")
                .font(.system(size: 12.5)).foregroundColor(Theme.textHint).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
        }
        .cardSurface()
    }

    private var widgetSyncCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("桌面圆环同步").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
            Text("把今日摘要同步到自己的 GitHub 私有仓库，供 Scriptable 桌面小组件读取。只上传热量数字，不上传食物、照片、档案或 API Key。")
                .font(.system(size: 13.5)).foregroundColor(Theme.sub)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            CheckRow(title: "启用桌面组件同步", isOn: widgetSyncEnabled) { widgetSyncEnabled.toggle() }
                .padding(.top, 10)
            FieldLabel("数据仓库 owner/repo").padding(.top, 14).padding(.bottom, 6)
            TextField("Sirui233/yufan-widget-sync", text: $widgetRepo)
                .textInputAutocapitalization(.never).autocorrectionDisabled().themedInput()
            FieldLabel("GitHub Token").padding(.top, 14).padding(.bottom, 6)
            if showWidgetToken {
                TextField("仅限摘要仓库 Contents 读写", text: $widgetToken)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().themedInput()
            } else {
                SecureField("仅限摘要仓库 Contents 读写", text: $widgetToken).themedInput()
            }
            CheckRow(title: "显示 Token", isOn: showWidgetToken) { showWidgetToken.toggle() }.padding(.top, 8)
            Text("建议新建 fine-grained token，仅授权这个私有仓库的 Contents 读写；Token 只存本机钥匙串。")
                .font(.system(size: 12)).foregroundColor(Theme.textHint).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            Text("状态：" + model.widgetSyncStatus)
                .font(.system(size: 12, weight: .medium)).foregroundColor(Theme.pinkDark).padding(.top, 8)
        }
        .cardSurface()
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("数据管理").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
            Text("饮食 \(model.foods.count) 条 · 运动 \(model.exercises.count) 条 · 体重 \(model.weights.count) 条。\nAI 已记住 \(FoodMemoryStore.shared.anchorCount) 种同款食物（仅本机）。清空记录后无法恢复。")
                .font(.system(size: 13.5)).foregroundColor(Theme.sub).padding(.top, 6).padding(.bottom, 12)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                OutlineButton(title: "清空全部记录", height: 46, action: { showClearConfirm = true })
                OutlineButton(title: "清空同款食物记忆", height: 46, action: { showClearMemoryConfirm = true })
            }
        }
        .cardSurface()
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("关于鱼饭 · v1.21.0")
                .font(.system(size: 15, weight: .bold)).foregroundColor(Theme.pinkDark)
            Text("好好吃饭，认真记录。\nAI 估算会参考本机内置的公开食物资料和你确认过的同款食物；资料可能过时或与品牌/做法不同，仅作参考，不构成医疗建议。记录与记忆仅保存在本机。")
                .font(.system(size: 12.5)).foregroundColor(Theme.sub).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warmStart)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    // MARK: Actions

    private func loadFromModel() {
        autoTarget = onboarded && model.autoTargetEnabled
        targetText = plain((autoTarget ? model.dailyTarget : model.manualTargetKcal))
        let s = model.aiSettings
        providerIndex = AIProvider.names.firstIndex(of: s.provider) ?? AIProvider.names.count - 1
        baseUrl = s.baseUrl
        modelName = s.model
        keyInput = model.apiKey
        widgetSyncEnabled = model.widgetSyncEnabled
        widgetRepo = model.widgetSyncRepo
        widgetToken = model.widgetSyncToken
        providersReady = true
    }

    private func saveSettings() {
        let useAuto = onboarded && autoTarget
        var manualValue: Double?
        if useAuto {
            model.setAutoTarget(true)
            if let r = model.recommendation() { targetText = String(r.calories) }
        } else {
            guard let t = parseNumber(targetText), t > 0, t <= 20000 else {
                alert = MessageAlert(title: "目标无效", message: "请填写 1–20000 之间的千卡数。")
                return
            }
            if onboarded { model.setAutoTarget(false) }
            model.manualTargetKcal = t
            manualValue = t
            targetText = plain(t)
        }
        let base = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let mdl = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.isEmpty && !(base.lowercased().hasPrefix("https://") || base.lowercased().hasPrefix("http://")) {
            alert = MessageAlert(title: "地址无效", message: "请输入 http:// 或 https:// 开头的地址。")
            return
        }
        if !key.isEmpty && (base.isEmpty || mdl.isEmpty) {
            alert = MessageAlert(title: "配置不完整", message: "填写 API Key 时，接口地址和模型名称不能为空。")
            return
        }
        let idx = min(max(providerIndex, 0), AIProvider.names.count - 1)
        model.saveAISettings(provider: AIProvider.names[idx], baseUrl: base, model: mdl, apiKey: key)
        model.saveWidgetSyncSettings(enabled: widgetSyncEnabled, repo: widgetRepo, token: widgetToken)
        hideKeyboard()
        _ = manualValue
        showToast("设置已保存")
        refreshBalance()
    }

    private func refreshBalance() {
        balanceSeq += 1
        let seq = balanceSeq
        let base = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty {
            balanceLoading = false
            balanceSummary = "未配置"
            balanceDetail = "保存 API Key 后可查看余额。"
            return
        }
        if !base.lowercased().contains("api.deepseek.com") {
            balanceLoading = false
            balanceSummary = "暂不支持"
            balanceDetail = "仅 DeepSeek 官方接口支持余额查询。"
            return
        }
        balanceLoading = true
        balanceSummary = "查询中…"
        balanceDetail = "正在查询…"
        let cfg = AIConfig(baseUrl: base, model: modelName.trimmingCharacters(in: .whitespacesAndNewlines), apiKey: key)
        Task {
            do {
                let b = try await AiClient.fetchBalance(cfg: cfg)
                await MainActor.run {
                    guard seq == balanceSeq else { return }
                    balanceLoading = false
                    if b.available {
                        balanceSummary = b.summary
                        balanceDetail = b.detail + "\n来源：DeepSeek 官方接口。"
                    } else {
                        balanceSummary = "账户不可用"
                        balanceDetail = b.detail + "\n余额不足或账户暂不可用。"
                    }
                }
            } catch {
                await MainActor.run {
                    guard seq == balanceSeq else { return }
                    balanceLoading = false
                    balanceSummary = "查询失败"
                    balanceDetail = error.localizedDescription + "\n请检查网络或 API Key 后重试。"
                }
            }
        }
    }

    private func showToast(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if toast == text { toast = nil }
        }
    }
}
