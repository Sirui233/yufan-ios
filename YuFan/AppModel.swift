import Foundation
import Security
import UIKit

enum KeychainStore {
    private static let service = "com.JKZR09.oFRZ3hs.yufan"
    static let aiAccount = "ai.apiKey"
    static let widgetAccount = "widget.githubToken"

    static func read(account: String = aiAccount) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ value: String, account: String = aiAccount) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

struct PendingAiTask: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: String
    var meal: Meal
    var description: String
    var targetRecordId: UUID?
    var createdAt: Date = Date()
}

final class AppModel: ObservableObject {
    @Published private(set) var foods: [FoodRecord] = []
    @Published private(set) var exercises: [ExerciseRecord] = []
    @Published private(set) var weights: [WeightRecord] = []
    @Published var profile: HealthProfile?
    @Published var aiSettings: AISettings
    @Published private(set) var apiKey: String
    @Published var widgetSyncEnabled: Bool
    @Published var widgetSyncRepo: String
    @Published private(set) var widgetSyncToken: String
    @Published private(set) var widgetSyncStatus: String = "未同步"
    @Published private(set) var appleWatchSyncEnabled: Bool
    @Published private(set) var appleWatchStatus: String = "未开启"
    @Published private(set) var pendingAiCount: Int = 0
    @Published private(set) var pendingAiBusy: Bool = false
    @Published var autoFillNotice: String? = nil

    private let defaults = UserDefaults.standard
    private let fm = FileManager.default
    private let profileKey = "yufan.profile"
    private let settingsKey = "yufan.aiSettings"
    private let manualTargetKey = "yufan.manualTargetKcal"
    private let exerciseWeightKey = "yufan.exerciseWeightKg"
    private let widgetEnabledKey = "yufan.widgetSync.enabled"
    private let widgetRepoKey = "yufan.widgetSync.repo"
    private let appleWatchSyncKey = "yufan.health.appleWatchSync"
    private var widgetSyncWork: DispatchWorkItem?
    private let widgetSyncQueue = DispatchQueue(label: "com.JKZR09.oFRZ3hs.widget-sync", qos: .utility)
    private var widgetSyncInFlight = false
    private var widgetSyncDirty = false
    private var pendingAi: [PendingAiTask] = []
    private var pendingAiRetryDelay: TimeInterval = 5

    private var docs: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var thumbsDir: URL { docs.appendingPathComponent("thumbnails", isDirectory: true) }
    private var foodsURL: URL { docs.appendingPathComponent("records.json") }
    private var exercisesURL: URL { docs.appendingPathComponent("exercises.json") }
    private var weightsURL: URL { docs.appendingPathComponent("weights.json") }
    private var pendingAiURL: URL { docs.appendingPathComponent("pending_ai_food.json") }

    init() {
        foods = Self.load([FoodRecord].self, from: Self.docsURL("records.json")) ?? []
        exercises = Self.load([ExerciseRecord].self, from: Self.docsURL("exercises.json")) ?? []
        var loadedWeights = Self.load([WeightRecord].self, from: Self.docsURL("weights.json")) ?? []
        loadedWeights.sort { $0.date < $1.date }
        weights = loadedWeights
        if let data = defaults.data(forKey: profileKey),
           let p = try? JSONDecoder().decode(HealthProfile.self, from: data) {
            profile = p
        } else {
            profile = nil
        }
        if let data = defaults.data(forKey: settingsKey),
           let s = try? JSONDecoder().decode(AISettings.self, from: data) {
            aiSettings = s
        } else {
            aiSettings = AISettings()
        }
        apiKey = KeychainStore.read() ?? ""
        widgetSyncEnabled = UserDefaults.standard.object(forKey: "yufan.widgetSync.enabled") == nil
            ? false : UserDefaults.standard.bool(forKey: "yufan.widgetSync.enabled")
        let savedRepo = (UserDefaults.standard.string(forKey: "yufan.widgetSync.repo") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        widgetSyncRepo = savedRepo.isEmpty ? "Sirui233/yufan-widget-sync" : savedRepo
        widgetSyncToken = KeychainStore.read(account: KeychainStore.widgetAccount) ?? ""
        appleWatchSyncEnabled = UserDefaults.standard.bool(forKey: "yufan.health.appleWatchSync")
        appleWatchStatus = appleWatchSyncEnabled ? "正在等待同步…" : "未开启"
        // Recalculate legacy records saved when the eat-back share was 50%.
        var creditsChanged = false
        for i in exercises.indices {
            let recalculated = ExerciseCalculator.creditFromBurned(exercises[i].burnedKcal)
            if abs(exercises[i].creditKcal - recalculated) > 0.001 {
                exercises[i].creditKcal = recalculated
                creditsChanged = true
            }
        }
        if creditsChanged { write(exercises, to: exercisesURL) }
        pendingAi = Self.load([PendingAiTask].self, from: pendingAiURL) ?? []
        pendingAiCount = pendingAi.count
        NetworkMonitor.shared.onChange = { [weak self] online in
            if online {
                self?.pendingAiRetryDelay = 5
                self?.processPendingAi()
            }
        }
        DispatchQueue.main.async { [weak self] in self?.processPendingAi() }
        // Seed missing same-food memories from already confirmed records. Existing anchors are kept.
        FoodMemoryStore.shared.seed(from: foods)
    }

    private static func docsURL(_ file: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(file)
    }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            // A damaged diary must never prevent the rest of the app from opening.
        }
    }

    private func saveFoods() { write(foods, to: foodsURL); scheduleWidgetSync() }
    private func saveExercises() { write(exercises, to: exercisesURL); scheduleWidgetSync() }
    private func saveWeights() { write(weights, to: weightsURL); scheduleWidgetSync() }

    private func persistProfile() {
        if let p = profile, let data = try? JSONEncoder().encode(p) {
            defaults.set(data, forKey: profileKey)
        } else {
            defaults.removeObject(forKey: profileKey)
        }
    }

    // MARK: Profile / targets

    var isOnboarded: Bool { profile != nil }

    func saveProfile(sex: Sex, age: Int, heightCm: Double, startWeightKg: Double,
                     activityLevel: Int, targetWeightKg: Double?, hasTarget: Bool) {
        let year = Calendar.current.component(.year, from: Date())
        profile = HealthProfile(sex: sex, ageBase: age, baseYear: year, heightCm: heightCm,
                                startWeightKg: startWeightKg, activityLevel: activityLevel,
                                targetWeightKg: hasTarget ? targetWeightKg : nil, autoTarget: true)
        persistProfile()
        saveWeight(date: DayKey.string(), weightKg: startWeightKg)
    }

    func setTargetWeight(_ value: Double) {
        guard var p = profile else { return }
        p.targetWeightKg = value
        profile = p
        persistProfile()
        scheduleWidgetSync()
    }

    func setAutoTarget(_ auto: Bool) {
        guard var p = profile else { return }
        p.autoTarget = auto
        profile = p
        persistProfile()
        scheduleWidgetSync()
    }

    func clearProfile() {
        profile = nil
        defaults.removeObject(forKey: profileKey)
        scheduleWidgetSync()
    }

    var manualTargetKcal: Double {
        get {
            let v = defaults.double(forKey: manualTargetKey)
            return v > 0 ? v : 1800
        }
        set {
            defaults.set(newValue, forKey: manualTargetKey)
            scheduleWidgetSync()
        }
    }

    var autoTargetEnabled: Bool { profile?.autoTarget ?? false }

    func recommendation() -> HealthCalculator.Recommendation? {
        guard let p = profile else { return nil }
        return HealthCalculator.calculate(profile: p, weightKg: currentWeightKg)
    }

    var dailyTarget: Double {
        if let p = profile, p.autoTarget, let r = recommendation() { return Double(r.calories) }
        return manualTargetKcal
    }

    // MARK: Diary helpers

    func foods(on date: String) -> [FoodRecord] {
        foods.filter { $0.date == date }
    }

    func exercises(on date: String) -> [ExerciseRecord] {
        exercises.filter { $0.date == date }
    }

    func consumed(on date: String) -> Double {
        foods(on: date).reduce(0) { $0 + $1.calories }
    }

    func exerciseCredit(on date: String) -> Double {
        exercises(on: date).reduce(0) { $0 + ExerciseCalculator.creditFromBurned($1.burnedKcal) }
    }

    /// Raw exercise burn across every source (manual, AI estimate and Apple Watch).
    func exerciseBurned(on date: String) -> Double {
        exercises(on: date).reduce(0) { $0 + max(0, $1.burnedKcal) }
    }

    // MARK: Apple Watch active energy (HealthKit, on-device only)

    func setAppleWatchSync(_ enabled: Bool) {
        appleWatchSyncEnabled = enabled
        defaults.set(enabled, forKey: appleWatchSyncKey)
        if !enabled {
            let before = exercises.count
            exercises.removeAll { $0.isAppleWatchAuto }
            if exercises.count != before { saveExercises() }
            appleWatchStatus = "已关闭"
            return
        }
        appleWatchStatus = "正在请求 Apple 健康权限…"
        HealthKitManager.shared.requestAuthorization { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                self.appleWatchStatus = "正在读取 Apple Watch 活动能量…"
                self.refreshAppleWatchData()
            case .failure(let error):
                self.appleWatchStatus = "授权失败：" + String(error.localizedDescription.prefix(70))
            }
        }
    }

    func refreshAppleWatchIfEnabled() {
        guard appleWatchSyncEnabled else { return }
        refreshAppleWatchData()
    }

    private func refreshAppleWatchData() {
        guard appleWatchSyncEnabled else { return }
        HealthKitManager.shared.fetchTodayWatchActiveEnergy { [weak self] result in
            guard let self = self, self.appleWatchSyncEnabled else { return }
            switch result {
            case .success(let value):
                self.applyAppleWatchEnergy(value.kcal, sampleCount: value.samples)
            case .failure(let error):
                self.appleWatchStatus = "读取失败：" + String(error.localizedDescription.prefix(70))
            }
        }
    }

    private func applyAppleWatchEnergy(_ energy: Double, sampleCount: Int) {
        let today = DayKey.string()
        let kcal = max(0, energy)
        let existingIndex = exercises.firstIndex { $0.date == today && $0.isAppleWatchAuto }
        if sampleCount == 0 || kcal < 0.5 {
            if let idx = existingIndex {
                exercises.remove(at: idx)
                saveExercises()
            }
            appleWatchStatus = sampleCount == 0
                ? "今日暂无 Apple Watch 数据，请检查健康读取权限"
                : "今日 Apple Watch 活动消耗为 0 kcal"
            return
        }
        let credit = ExerciseCalculator.creditFromBurned(kcal)
        if let idx = existingIndex {
            var rec = exercises[idx]
            rec.name = "Apple Watch"
            rec.minutes = 0
            rec.weightKg = exerciseWeightKg
            rec.burnedKcal = kcal
            rec.creditKcal = credit
            rec.manualCalories = false
            rec.estimatedByAi = false
            rec.healthSource = "apple_watch"
            rec.createdAt = Date()
            exercises[idx] = rec
        } else {
            var rec = ExerciseRecord(date: today, name: "Apple Watch", minutes: 0,
                                     weightKg: exerciseWeightKg, burnedKcal: kcal,
                                     creditKcal: credit, manualCalories: false,
                                     estimatedByAi: false, createdAt: Date())
            rec.healthSource = "apple_watch"
            exercises.append(rec)
        }
        saveExercises()
        appleWatchStatus = "今日活动消耗 " + String(Int(kcal.rounded())) + " kcal，已加入运动"
    }

    func allowance(on date: String) -> Double {
        dailyTarget + exerciseCredit(on: date)
    }

    func addFood(_ record: FoodRecord) {
        foods.append(record)
        saveFoods()
    }

    func updateFood(_ record: FoodRecord) {
        if let i = foods.firstIndex(where: { $0.id == record.id }) {
            foods[i] = record
        } else {
            foods.append(record)
        }
        saveFoods()
    }

    func removeFood(_ record: FoodRecord) {
        deleteThumb(record.thumb)
        foods.removeAll { $0.id == record.id }
        saveFoods()
    }

    func addExercise(_ record: ExerciseRecord) {
        exercises.append(record)
        saveExercises()
    }

    func removeExercise(_ record: ExerciseRecord) {
        exercises.removeAll { $0.id == record.id }
        saveExercises()
    }

    // MARK: Weight

    func saveWeight(date: String, weightKg: Double) {
        if let i = weights.firstIndex(where: { $0.date == date }) {
            weights[i].weightKg = weightKg
            weights[i].createdAt = Date()
        } else {
            weights.append(WeightRecord(date: date, weightKg: weightKg, createdAt: Date()))
        }
        weights.sort { $0.date < $1.date }
        saveWeights()
    }

    func removeWeight(_ record: WeightRecord) {
        weights.removeAll { $0.id == record.id }
        saveWeights()
    }

    var currentWeightKg: Double {
        if let latest = weights.last { return latest.weightKg }
        return profile?.startWeightKg ?? 60
    }

    func weight(on date: String) -> WeightRecord? {
        weights.first { $0.date == date }
    }

    // MARK: Settings / Keychain

    // MARK: Private GitHub summary sync for the optional Scriptable home widget

    /// Saves the user's private sync settings and uploads one fresh summary immediately.
    func saveWidgetSyncSettings(enabled: Bool, repo: String, token: String) {
        widgetSyncEnabled = enabled
        let cleanRepo = repo.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://github.com/", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        widgetSyncRepo = cleanRepo.isEmpty ? "Sirui233/yufan-widget-sync" : cleanRepo
        widgetSyncToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(widgetSyncEnabled, forKey: widgetEnabledKey)
        defaults.set(widgetSyncRepo, forKey: widgetRepoKey)
        KeychainStore.save(widgetSyncToken, account: KeychainStore.widgetAccount)
        if !widgetSyncEnabled {
            widgetSyncWork?.cancel()
            widgetSyncWork = nil
            widgetSyncDirty = false
            widgetSyncStatus = "已关闭"
        } else if widgetSyncToken.isEmpty {
            widgetSyncWork?.cancel()
            widgetSyncWork = nil
            widgetSyncDirty = false
            widgetSyncStatus = "请填写 GitHub Token"
        } else {
            scheduleWidgetSync(delay: 0.1)
        }
    }

    /// Called when the app moves to background, so the last records are already reflected upstream.
    func syncWidgetNow() {
        guard widgetSyncEnabled, !widgetSyncToken.isEmpty, !widgetSyncRepo.isEmpty else { return }
        widgetSyncWork?.cancel()
        widgetSyncWork = nil
        // Only flush real changes. A sync already in flight will pick up this dirty flag when it finishes.
        if widgetSyncDirty { requestWidgetSync() }
    }

    private func scheduleWidgetSync(delay: TimeInterval = 0.6) {
        guard widgetSyncEnabled, !widgetSyncToken.isEmpty, !widgetSyncRepo.isEmpty else { return }
        widgetSyncDirty = true
        widgetSyncWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.widgetSyncWork = nil
            self?.requestWidgetSync()
        }
        widgetSyncWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// All uploads run one-at-a-time on a private serial queue. Multiple changes collapse into
    /// at most one follow-up upload carrying the latest in-memory summary.
    private func requestWidgetSync() {
        guard widgetSyncEnabled else { return }
        guard !widgetSyncInFlight else { return } // dirty stays true; completion will start the follow-up
        let repo = widgetSyncRepo
        let token = widgetSyncToken
        guard !token.isEmpty else { widgetSyncStatus = "请填写 GitHub Token"; return }
        let pieces = repo.split(separator: "/", omittingEmptySubsequences: true)
        guard pieces.count == 2 else { widgetSyncStatus = "仓库格式应为 owner/repo"; return }

        widgetSyncDirty = false
        let today = DayKey.string()
        let eaten = consumed(on: today)
        let targetNow = dailyTarget
        let creditNow = exerciseCredit(on: today)
        let allowed = targetNow + creditNow
        let left = allowed - eaten
        let fraction = allowed > 0 ? max(0, min(1, eaten / allowed)) : 0
        let now = Date()
        let payload: [String: Any] = [
            "schema": 1,
            "date": today,
            "consumed": Int(eaten.rounded()),
            "allowance": Int(allowed.rounded()),
            "remaining": Int(left.rounded()),
            "percent": Int((fraction * 100).rounded()),
            "target": Int(targetNow.rounded()),
            "exerciseCredit": Int(creditNow.rounded()),
            "updatedAt": ISO8601DateFormatter().string(from: now),
            "updatedAtMs": Int64(now.timeIntervalSince1970 * 1000.0)
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            widgetSyncDirty = true
            widgetSyncStatus = "摘要生成失败"
            return
        }
        widgetSyncInFlight = true
        widgetSyncStatus = "正在同步…"
        widgetSyncQueue.async { [weak self] in
            let result: Result<Void, Error>
            do {
                try Self.pushWidgetSummary(repo: repo, token: token, payload: body)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.widgetSyncInFlight = false
                guard self.widgetSyncEnabled else { return }
                // Settings changed while this request was running: discard its status, use new settings.
                if self.widgetSyncRepo != repo || self.widgetSyncToken != token {
                    if self.widgetSyncDirty { self.requestWidgetSync() }
                    return
                }
                // Coalesce all edits that happened during this upload into one fresh follow-up.
                if self.widgetSyncDirty {
                    self.requestWidgetSync()
                    return
                }
                switch result {
                case .success:
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "zh_CN")
                    f.dateFormat = "HH:mm"
                    self.widgetSyncStatus = "已同步 " + f.string(from: Date())
                case .failure(let error):
                    // Allow the next foreground/background flush or data change to retry automatically.
                    self.widgetSyncDirty = true
                    self.widgetSyncStatus = "同步失败：" + String(error.localizedDescription.prefix(80))
                }
            }
        }
    }

    private static func pushWidgetSummary(repo: String, token: String, payload: Data) throws {
        let pieces = repo.split(separator: "/")
        guard pieces.count == 2 else { throw NSError(domain: "YuFanSync", code: 1, userInfo: [NSLocalizedDescriptionKey: "仓库格式应为 owner/repo"]) }
        let endpoint = "https://api.github.com/repos/\(pieces[0])/\(pieces[1])/contents/summary.json"
        let myPayload = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any]
        let myStamp = (myPayload?["updatedAtMs"] as? NSNumber)?.int64Value ?? 0
        let backoff: [TimeInterval] = [0.35, 0.7, 1.4, 2.5]
        var lastConflictMessage = "HTTP 409"

        // Conflicts are resolved optimistically and safely:
        // 1. Every GET has a unique query + no-cache headers, so it can never reuse a stale SHA.
        // 2. If GitHub already holds our exact or a newer summary, the write already succeeded.
        // 3. Only an older remote version is replaced, using the freshly fetched SHA.
        for attempt in 0..<5 {
            let nonce = Int64(Date().timeIntervalSince1970 * 1000.0)
            let getEndpoint = endpoint + "?ref=main&_=\(nonce)-\(attempt)"
            var get = URLRequest(url: URL(string: getEndpoint)!)
            get.httpMethod = "GET"
            get.timeoutInterval = 20
            get.cachePolicy = .reloadIgnoringLocalCacheData
            for (k, v) in githubHeaders(token) { get.setValue(v, forHTTPHeaderField: k) }
            get.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
            get.setValue("no-cache", forHTTPHeaderField: "Pragma")
            let (getData, getCode, getError) = perform(get)
            if let getError = getError { throw getError }
            var sha: String?
            if getCode == 200 {
                guard let obj = try JSONSerialization.jsonObject(with: getData) as? [String: Any],
                      let existing = obj["sha"] as? String else {
                    throw NSError(domain: "YuFanSync", code: getCode, userInfo: [NSLocalizedDescriptionKey: "GitHub 返回内容无法解析"])
                }
                sha = existing
                // Inspect the version that is actually on the server right now.
                if let encoded = obj["content"] as? String {
                    let cleaned = encoded.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
                    if let remoteData = Data(base64Encoded: cleaned),
                       let remoteAny = try? JSONSerialization.jsonObject(with: remoteData),
                       let remoteObj = remoteAny as? [String: Any],
                       let remoteStamp = (remoteObj["updatedAtMs"] as? NSNumber)?.int64Value,
                       remoteStamp >= myStamp {
                        // A duplicate or newer upload already won the race. Nothing left to write.
                        return
                    }
                }
            } else if getCode != 404 {
                throw NSError(domain: "YuFanSync", code: getCode, userInfo: [NSLocalizedDescriptionKey: githubMessage(getData, code: getCode)])
            }

            var put = URLRequest(url: URL(string: endpoint)!)
            put.httpMethod = "PUT"
            put.timeoutInterval = 25
            put.cachePolicy = .reloadIgnoringLocalCacheData
            for (k, v) in githubHeaders(token) { put.setValue(v, forHTTPHeaderField: k) }
            put.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            var body: [String: Any] = [
                "message": "Update YuFan widget summary",
                "content": payload.base64EncodedString(),
                "branch": "main"
            ]
            if let sha = sha { body["sha"] = sha }
            put.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (putData, putCode, putError) = perform(put)
            if let putError = putError { throw putError }
            if putCode == 200 || putCode == 201 { return }
            lastConflictMessage = githubMessage(putData, code: putCode)
            if putCode == 409 && attempt < backoff.count {
                Thread.sleep(forTimeInterval: backoff[attempt])
                continue
            }
            throw NSError(domain: "YuFanSync", code: putCode, userInfo: [NSLocalizedDescriptionKey: lastConflictMessage])
        }
        throw NSError(domain: "YuFanSync", code: 409, userInfo: [NSLocalizedDescriptionKey: lastConflictMessage])
    }

    private static func githubHeaders(_ token: String) -> [String: String] {
        return [
            "Authorization": "Bearer " + token,
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "YuFan-iOS-WidgetSync"
        ]
    }

    private static func githubMessage(_ data: Data, code: Int) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = obj["message"] as? String, !msg.isEmpty {
            return "HTTP \(code) \(msg)"
        }
        return "HTTP \(code)"
    }

    private static func perform(_ request: URLRequest) -> (Data, Int, Error?) {
        let semaphore = DispatchSemaphore(value: 0)
        var outData = Data()
        var outCode = 0
        var outError: Error?
        URLSession.shared.dataTask(with: request) { data, response, error in
            outData = data ?? Data()
            outCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            outError = error
            semaphore.signal()
        }.resume()
        if semaphore.wait(timeout: .now() + 30) == .timedOut {
            return (Data(), 0, NSError(domain: "YuFanSync", code: -1, userInfo: [NSLocalizedDescriptionKey: "网络请求超时"]))
        }
        return (outData, outCode, outError)
    }

    func saveAISettings(provider: String, baseUrl: String, model: String, apiKey newKey: String) {
        let trimmedBase = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        aiSettings = AISettings(provider: provider, baseUrl: trimmedBase, model: trimmedModel)
        if let data = try? JSONEncoder().encode(aiSettings) { defaults.set(data, forKey: settingsKey) }
        apiKey = trimmedKey
        KeychainStore.save(trimmedKey)
    }

    func aiConfig() -> AIConfig? {
        let base = aiSettings.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = aiSettings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !model.isEmpty, !key.isEmpty else { return nil }
        return AIConfig(baseUrl: base, model: model, apiKey: key)
    }

    var exerciseWeightKg: Double {
        let v = defaults.double(forKey: exerciseWeightKey)
        return v > 0 ? v : 60
    }

    func setExerciseWeightKg(_ v: Double) {
        if v > 0 { defaults.set(v, forKey: exerciseWeightKey) }
    }

    // MARK: Data management

    func clearAllData() {
        foods = []
        exercises = []
        weights = []
        saveFoods()
        saveExercises()
        saveWeights()
        if let files = try? fm.contentsOfDirectory(at: thumbsDir, includingPropertiesForKeys: nil) {
            for f in files { try? fm.removeItem(at: f) }
        }
    }

    /// Clears only the local same-food AI memory; diary, health profile and API settings stay intact.
    func clearFoodMemory() {
        FoodMemoryStore.shared.clearMemory()
        objectWillChange.send()
    }

    // MARK: Offline AI queue (text descriptions only)

    /// Stores an unmatched food description locally when the network is down. No API key or
    /// photo is written into this queue; only the text the user chose to estimate and its meal/date.
    @MainActor
    func enqueuePendingAi(description: String, date: String, meal: Meal, targetRecordId: UUID?) {
        let task = PendingAiTask(date: date, meal: meal, description: description, targetRecordId: targetRecordId)
        pendingAi.append(task)
        write(pendingAi, to: pendingAiURL)
        pendingAiCount = pendingAi.count
    }

    /// Called at launch, on resume/connectivity restoration and after queuing. Successful results
    /// are written into the original date/meal; network failures keep the task for the next retry.
    func processPendingAi() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.processPendingAiOnMain()
        }
    }

    @MainActor
    private func processPendingAiOnMain() {
        guard !pendingAiBusy, !pendingAi.isEmpty, NetworkMonitor.shared.isOnline, let cfg = aiConfig() else { return }
        pendingAiBusy = true
        let snapshot = pendingAi
        Task { [weak self] in
            guard let self = self else { return }
            var completed = 0
            var reportLines: [String] = []
            for task in snapshot {
                do {
                    let r = try await AiClient.analyzeByDescription(cfg: cfg, description: task.description)
                    guard r.grams > 0, r.kcalPer100g > 0 else { continue }
                    let total = round1(r.kcalPer100g * r.grams / 100.0)
                    let density = total * 100.0 / r.grams
                    if let target = task.targetRecordId, let i = self.foods.firstIndex(where: { $0.id == target }) {
                        var rec = self.foods[i]
                        rec.name = task.description
                        rec.calories = total
                        rec.grams = r.grams
                        rec.kcalPer100g = density
                        rec.densityUnit = "g"
                        rec.source = .aiText
                        rec.sourceDetail = "离线暂存后联网自动估算"
                        rec.note = r.note
                        self.foods[i] = rec
                        FoodMemoryStore.shared.remember(description: rec.name, modelName: r.foodName,
                                                         kcalPer100g: rec.kcalPer100g, grams: rec.grams)
                    } else {
                        var rec = FoodRecord(date: task.date, meal: task.meal, name: task.description,
                                             calories: total, grams: r.grams, kcalPer100g: density,
                                             densityUnit: "g", source: .aiText,
                                             sourceDetail: "离线暂存后联网自动估算", note: r.note,
                                             thumb: "", createdAt: Date())
                        rec.thumb = ""
                        self.foods.append(rec)
                        FoodMemoryStore.shared.remember(description: rec.name, modelName: r.foodName,
                                                         kcalPer100g: rec.kcalPer100g, grams: rec.grams)
                    }
                    self.pendingAi.removeAll { $0.id == task.id }
                    self.saveFoods()
                    self.write(self.pendingAi, to: pendingAiURL)
                    self.pendingAiCount = self.pendingAi.count
                    completed += 1
                    reportLines.append("• \(task.description)：约 \(fmt1(total)) kcal，\(fmt1(r.grams))g")
                } catch {
                    if AiClient.isNetworkFailure(error) { break }
                    // API/model answered but could not estimate this wording. Never spin forever:
                    // preserve it as an ordinary editable diary row and tell the user.
                    let why = error.localizedDescription
                    if let target = task.targetRecordId, let i = self.foods.firstIndex(where: { $0.id == target }) {
                        self.foods[i].note = "AI暂时无法判断这份修改后的描述：\(why)。原记录保留，可点开手动修改或再次评估。"
                        reportLines.append("• \(task.description)：AI暂时无法判断，原记录未改动，可点开修改后重试")
                    } else {
                        var placeholder = FoodRecord(date: task.date, meal: task.meal, name: task.description,
                                                     calories: 0, grams: 0, kcalPer100g: 0,
                                                     densityUnit: "g", source: .aiText,
                                                     sourceDetail: "AI暂时无法判断，等待修改描述", note: why,
                                                     thumb: "", createdAt: Date())
                        self.foods.append(placeholder)
                        reportLines.append("• \(task.description)：AI暂时无法判断，已保存为可修改的待补全条目（点开可改描述再评估）")
                    }
                    self.pendingAi.removeAll { $0.id == task.id }
                    self.saveFoods()
                    self.write(self.pendingAi, to: pendingAiURL)
                    self.pendingAiCount = self.pendingAi.count
                    completed += 1
                }
            }
            self.pendingAiBusy = false
            if completed > 0 {
                self.pendingAiRetryDelay = 5
                let report = reportLines.joined(separator: "\n")
                self.autoFillNotice = "处理结果（已存入你原来选择的日期和餐次）：\n\(report)\n\n想改食物描述、热量或克重，直接点餐单里的这条食物，就能像普通记录一样修改；改好描述后可再点 AI 评估。"
                self.objectWillChange.send()
            }
            if !self.pendingAi.isEmpty && NetworkMonitor.shared.isOnline {
                let delay = self.pendingAiRetryDelay
                self.pendingAiRetryDelay = min(60, delay * 2)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.processPendingAi()
                }
            }
        }
    }

    func pendingAiBannerText() -> String {
        if pendingAiCount <= 0 { return "" }
        if pendingAiBusy { return "⏳ 网络已恢复，AI 正在补算 \(pendingAiCount) 条估算，请稍候…" }
        if NetworkMonitor.shared.isOnline { return "⏳ 网络已恢复，正在准备 AI 补算 \(pendingAiCount) 条（点此立即重试）" }
        return "⏳ 有 \(pendingAiCount) 条 AI 估算等待网络，联网后自动补进对应餐单"
    }

    // MARK: Thumbnails

    func saveThumbnail(_ image: UIImage, id: UUID) -> String {
        let side: CGFloat = 192
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let square = renderer.image { _ in
            let w = max(image.size.width, 1)
            let h = max(image.size.height, 1)
            let scale = max(side / w, side / h)
            let drawW = w * scale
            let drawH = h * scale
            image.draw(in: CGRect(x: (side - drawW) / 2, y: (side - drawH) / 2, width: drawW, height: drawH))
        }
        guard let data = square.jpegData(compressionQuality: 0.86) else { return "" }
        do {
            try fm.createDirectory(at: thumbsDir, withIntermediateDirectories: true)
            let name = "rec_\(id.uuidString).jpg"
            try data.write(to: thumbsDir.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return ""
        }
    }

    func thumbnailURL(_ name: String) -> URL? {
        guard !name.isEmpty, name == URL(fileURLWithPath: name).lastPathComponent else { return nil }
        let url = thumbsDir.appendingPathComponent(name)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    private func deleteThumb(_ name: String) {
        guard let url = thumbnailURL(name) else { return }
        try? fm.removeItem(at: url)
    }
}
