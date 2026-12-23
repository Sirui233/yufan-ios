import Foundation
import UIKit

enum AIClientError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        }
    }
}

enum AiClient {
    /// Connection/DNS/timeout failures only; API/auth/JSON errors must stay visible.
    static func isNetworkFailure(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .timedOut, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff,
                 .secureConnectionFailed, .resourceUnavailable:
                return true
            default: return false
            }
        }
        let ns = error as NSError
        return ns.domain == NSURLErrorDomain
    }

    private static let systemPrompt = """
    你是一位严谨的营养分析助手。先判断照片类型，只能选择一种：
    A. 如果照片里是可辨认的食品营养成分表/能量标签（包括包装背面的营养成分表），kind 必须是 "label"。此时绝对不要猜测或自行估算热量，只读取标签上的能量数值。优先读取「每100g」或「每100mL」那一列；如果标签只给「每份」能量，energy_basis 用 "per_serving"，并填 serving_size 和 serving_unit。energy_value 必须是该基准下的原始数值，energy_unit 只能是 "kJ" 或 "kcal"；不要输出 NRV%。如果营养标签模糊、看不全或无法确认能量数字，返回 {"error":"营养标签看不清，请靠近拍清能量那一行"}，不要猜。
    B. 如果照片是普通食物/餐盘（没有可读营养标签），kind 是 "food"。请根据可见的可食用部分估算：kcal_per_100g 是这种食物每100克可食部分的热量密度（千卡），estimated_grams 是画面中所有可食用部分的总克重；考虑烹调油、糖和酱汁，但仍只是估算。confidence 必须如实反映识别可靠度：0.8到1为高，0.5到0.79为中，低于0.5为低。confidence_reason 用一句简短中文说明判断依据；若为中/低，必须具体说明是哪里看不出来（如份量、遮挡、油量、食物外观不清）。improve_tip 用一句可操作的中文告诉用户怎么调整拍摄或补充信息能提高置信度；高置信度时可写“保持这样拍即可”。如果画面里没有可识别的食物或标签，返回 {"error":"没有识别到食物或营养标签"}。
    只返回一个 JSON 对象，不要 Markdown 代码块，不要额外解释。格式必须严格为以下两种之一：
    {"kind":"food","food_name":"简洁中文食物名，多种用顿号连接","kcal_per_100g":数字,"estimated_grams":数字,"confidence":0到1的小数,"confidence_reason":"置信度依据或为何不够高","improve_tip":"一句拍摄调整建议","note":"不超过35字的估算说明"}
    {"kind":"label","food_name":"产品名，读不到就写包装食品","energy_value":数字,"energy_unit":"kJ或kcal","energy_basis":"per100g或per100ml或per_serving","serving_size":数字或0,"serving_unit":"g或mL或空字符串","confidence":0到1的小数,"confidence_reason":"置信度依据或为何不够高","improve_tip":"一句拍摄调整建议","note":"不超过35字的读数说明"}
    """

    private static let userPrompt = """
    先判断这是普通食物照片还是食品营养标签。普通食物请给出每100克热量密度和估算克重；营养标签只读取原始能量数值、单位、基准（必要时读每份大小），不要自行猜热量。只输出 JSON。
    """

    private static let refinePrompt = """
    用户补充描述优先：本次必须结合随附的原图和用户描述重新估算普通食物。用户已经看过照片，并亲自修改/补充了食物描述。描述中的信息与画面同等重要，其中明确写出的份量、克重、数量或实际吃了多少是用户确认的事实，优先级高于照片的视觉估算。
    如果描述写了克重（如“这份180克”“大概150g”“0.2kg”），estimated_grams 必须使用用户给出的实际摄入克重（千克换算为克）；如果写的是个数、份数、碗数、杯数并给出重量或可换算份量，estimated_grams 必须是按该数量换算后的总可食克重；如果写“只吃了一半/实际吃了…”等，estimated_grams 必须填写实际吃掉的部分，而不是整份。不得忽略、改回或替换用户明确给出的重量。
    kcal_per_100g 仍填写该食物每100克的热量密度，但要吸收描述里的食物种类、品牌、做法、配料、用油、糖等信息；最终总热量 = kcal_per_100g × estimated_grams ÷ 100。仅当用户描述没有提供份量或数量时，才根据照片估计克重。confidence_reason 和 note 要简短说明已按用户描述调整（尤其是明确克重）。
    本次必须是普通食物 kind=food，即使描述补充了包装、品牌等信息也返回 food JSON；只有照片其实是可读营养标签时才返回 label。不要声称忽略图片，不要只复述描述，必须同时参考两者。
    """

    private static let textOnlyPrompt = """
    你是一位严谨的营养分析助手。用户只提供了一段食物描述，没有照片；描述可能包含食物名、品牌、做法、配料、克重、数量或实际吃了多少。请根据描述、常见做法和常见市售产品，估算这种食物每100克可食部分的热量密度（kcal_per_100g）和实际摄入克重（estimated_grams）。如果用户明确写了克重（如150克、150g、0.2kg）或份量/数量，estimated_grams 必须采用用户给出的实际摄入量并换算为克，不得用典型份量覆盖；只有没有明确份量时才估一份典型食用量。kcal_per_100g 要吸收描述中的做法、配料、品牌等信息；最终总热量按密度×克重÷100计算。不要假装看到了实物；其余不确定信息在 confidence_reason 说明，在 improve_tip 告诉用户可补充什么（品牌口味、配料、是否油炸、实际克重）。confidence：0.8到1为高，0.5到0.79为中，低于0.5为低。只返回一个 JSON 对象，不要 Markdown，不要额外解释，格式必须为：{"kind":"food","food_name":"规范化食物名","kcal_per_100g":数字,"estimated_grams":数字,"confidence":0到1的小数,"confidence_reason":"一句置信度依据","improve_tip":"一句改进建议","note":"不超过35字的估算说明"}。如果完全无法判断是什么食物，返回 {"error":"无法根据这段描述判断食物"}。
    """

    // MARK: Image preparation

    private static func scaledImage(_ image: UIImage, ensureShortSideAtLeast768: Bool) -> UIImage {
        let w = max(image.size.width, 1)
        let h = max(image.size.height, 1)
        var target = image.size
        if ensureShortSideAtLeast768 {
            let short = min(w, h)
            if short < 768 {
                let scale = 768.0 / short
                target = CGSize(width: w * scale, height: h * scale)
            }
        } else if max(w, h) < 768 {
            let scale = 768.0 / max(w, h)
            target = CGSize(width: w * scale, height: h * scale)
        }
        if target == image.size { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func jpegBase64(_ image: UIImage, ensureShortSideAtLeast768: Bool) -> String? {
        let scaled = scaledImage(image, ensureShortSideAtLeast768: ensureShortSideAtLeast768)
        guard let data = scaled.jpegData(compressionQuality: 0.84) else { return nil }
        return data.base64EncodedString()
    }

    // MARK: Public API

    static func analyze(cfg: AIConfig, image: UIImage) async throws -> AIFoodResult {
        guard let b64 = jpegBase64(image, ensureShortSideAtLeast768: false) else {
            throw AIClientError.message("无法读取这张图片")
        }
        return try await analyzeInternal(cfg: cfg, base64Jpeg: b64, userDescription: nil)
    }

    /// Same photo + edited full description. Explicit weight/count in the description overrides visual estimates.
    static func analyzeWithDescription(cfg: AIConfig, image: UIImage, description: String) async throws -> AIFoodResult {
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else { throw AIClientError.message("请先填写食物描述") }
        guard let b64 = jpegBase64(image, ensureShortSideAtLeast768: true) else {
            throw AIClientError.message("无法读取这张图片")
        }
        let result = try await analyzeInternal(cfg: cfg, base64Jpeg: b64, userDescription: desc)
        if result.isLabel { throw AIClientError.message("按描述重估应返回普通食物结果，请稍后重试") }
        return result
    }

    private static func analyzeInternal(cfg: AIConfig, base64Jpeg: String, userDescription: String?) async throws -> AIFoodResult {
        let base = try normalizedBase(cfg.baseUrl)
        let model = try required(cfg.model, "还没有填写模型名称")
        let key = try required(cfg.apiKey, "还没有填写 API Key")
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        guard let url = URL(string: endpoint) else { throw AIClientError.message("接口地址格式不正确") }
        let refine = !(userDescription ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let system = refine ? systemPrompt + "\n" + refinePrompt : systemPrompt
        let text: String
        if refine {
            text = "请同时参考随附的原照片和下面的用户描述，重新估算这份普通食物的热量密度和实际摄入克重。\n用户描述：「\(userDescription!)」\n再次强调：描述里明确写出的克重、份量、数量或实际吃掉多少是用户确认的事实，必须覆盖照片的初始视觉估算；如果描述没有明确份量，才按照片估算。只输出规定的 JSON。"
        } else {
            text = userPrompt
        }
        let content: [[String: Any]] = [
            ["type": "text", "text": text],
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(base64Jpeg)"]]
        ]
        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": content]
            ],
            "temperature": 0,
            "stream": false
        ]
        let body = try await post(url: url, key: key, payload: payload, timeout: 120)
        let responseText = try messageContent(from: body, emptyError: "接口没有返回识别结果", missingError: "接口响应里缺少 message")
        let obj = try jsonObject(from: responseText)
        let err = stringValue(obj["error"])
        if !err.isEmpty { throw AIClientError.message(err) }
        let kindRaw = stringValue(obj["kind"]).isEmpty ? stringValue(obj["type"]) : stringValue(obj["kind"])
        let kind = (kindRaw.isEmpty ? "food" : kindRaw).lowercased()
        let isLabel = (obj["is_label"] as? Bool ?? false) || kind.contains("label") || kind.contains("nutrition") || kind.contains("标签")
        if isLabel { return try parseLabel(obj) }
        var result = try parseFood(obj)
        FoodMemoryStore.shared.refineAiFoodResult(&result, userDescription: refine ? userDescription : nil)
        return result
    }

    /// Text-only estimate used only when there is no photo (manual record).
    static func analyzeByDescription(cfg: AIConfig, description: String) async throws -> AIFoodResult {
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else { throw AIClientError.message("请先填写食物描述") }
        // Same confirmed food: zero-network, zero-token reuse of the user's final values.
        if let cached = FoodMemoryStore.shared.cachedTextResult(description: desc) { return cached }
        let base = try normalizedBase(cfg.baseUrl)
        let model = try required(cfg.model, "还没有填写模型名称")
        let key = try required(cfg.apiKey, "还没有填写 API Key")
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        guard let url = URL(string: endpoint) else { throw AIClientError.message("接口地址格式不正确") }
        var user = "食物描述：「\(desc)」。请只根据这段文字估算这种食物每100克的热量密度和实际摄入克重；描述中明确写出的克重、份量或数量是用户确认的事实，必须直接采用（换算为克），不要改成一份典型食用量；没有明确份量时才估典型份量。如果品牌、配方或其他信息不明确，请在 confidence_reason 中说明。不要声称看到了实物照片。只输出规定的 JSON。"
        let hint = FoodMemoryStore.shared.buildReferenceHint(desc)
        if !hint.isEmpty {
            user += "\n\n" + hint + "\n请把上述资料当作软参考：同一食物名称可能对应不同品牌、做法或份量，要结合用户本次的限定词和明确克重重新估算，只输出规定的 JSON。"
        }
        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": textOnlyPrompt],
                ["role": "user", "content": user]
            ],
            "temperature": 0,
            "stream": false
        ]
        let body = try await post(url: url, key: key, payload: payload, timeout: 120)
        let responseText = try messageContent(from: body, emptyError: "接口没有返回估算结果", missingError: "接口响应里缺少 message")
        let obj = try jsonObject(from: responseText)
        let err = stringValue(obj["error"])
        if !err.isEmpty { throw AIClientError.message(err) }
        var r = try parseFood(obj)
        if r.isLabel { throw AIClientError.message("文字估算返回了意外的类型") }
        FoodMemoryStore.shared.refineAiFoodResult(&r, userDescription: desc)
        return r
    }

    // MARK: Exercise

    static func estimateExerciseBurn(cfg: AIConfig, activity: String, minutes: Double, weightKg: Double) async throws -> AIExerciseEstimate {
        let base = try normalizedBase(cfg.baseUrl)
        let model = try required(cfg.model, "还没有填写模型名称")
        let key = try required(cfg.apiKey, "还没有填写 API Key")
        let name = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AIClientError.message("请填写运动项目") }
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        guard let url = URL(string: endpoint) else { throw AIClientError.message("接口地址格式不正确") }
        let system = """
        你是一位运动生理与营养估算助手。用户会给出运动项目、持续分钟数和体重（kg），请你估算这项运动在这段时间内总共消耗的热量（千卡）。请结合该运动的常见动作强度、MET 强度和用户体重时长给出合理估算；如果项目较具体（如某球类、舞蹈、器械训练），按常见中等偏高参与强度估计；如果项目很模糊，给出保守合理的常见强度，并在 assumption 说明你的假设。只返回一个 JSON 对象，不要 Markdown，不要额外解释，格式：{"burned_kcal":数字,"met":数字,"assumption":"不超过40字的估算假设"}。如果完全无法判断是什么运动，返回 {"error":"无法判断这项运动的消耗"}。
        """
        let user = "运动项目：「\(name)」；持续 \(plain(minutes)) 分钟；体重 \(plain(weightKg)) kg。请估算这次运动总共消耗多少千卡，只输出规定的 JSON。"
        let payload: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "stream": false
        ]
        let body = try await post(url: url, key: key, payload: payload, timeout: 120)
        let responseText = try messageContent(from: body, emptyError: "接口没有返回运动估算结果", missingError: "接口响应里缺少 message")
        let obj = try jsonObject(from: responseText)
        let err = stringValue(obj["error"])
        if !err.isEmpty { throw AIClientError.message(err) }
        let burned = firstNumber(obj, ["burned_kcal", "calories_burned", "calories_kcal", "calories", "kcal", "burned"])
        guard let b = burned, b.isFinite, b > 0, b <= 50000 else {
            throw AIClientError.message("模型没有返回有效的运动消耗热量")
        }
        let met = firstNumber(obj, ["met", "mets"]) ?? 0
        let assumption = stringValue(obj["assumption"]).isEmpty ? stringValue(obj["note"]) : stringValue(obj["assumption"])
        return AIExerciseEstimate(burnedKcal: b, met: met.isFinite ? met : 0, assumption: assumption)
    }

    // MARK: Balance

    static func fetchBalance(cfg: AIConfig) async throws -> AIBalance {
        let base = try normalizedBase(cfg.baseUrl)
        let key = try required(cfg.apiKey, "还没有填写 API Key")
        var rootBase = base
        if rootBase.hasSuffix("/chat/completions") {
            rootBase.removeLast("/chat/completions".count)
        }
        if rootBase.hasSuffix("/v1") { rootBase.removeLast(3) }
        while rootBase.hasSuffix("/") { rootBase.removeLast() }
        let endpoint = rootBase.hasSuffix("/user/balance") ? rootBase : rootBase + "/user/balance"
        guard let url = URL(string: endpoint) else { throw AIClientError.message("接口地址格式不正确") }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw AIClientError.message("没有收到有效响应") }
        guard (200..<300).contains(http.statusCode) else {
            throw AIClientError.message("余额接口返回 HTTP \(http.statusCode)：\(extractApiError(data))")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIClientError.message("余额接口返回格式异常")
        }
        let available: Bool
        if let n = obj["is_available"] as? NSNumber { available = n.boolValue } else { available = true }
        var summaryParts: [String] = []
        var detailParts: [String] = []
        if let infos = obj["balance_infos"] as? [[String: Any]] {
            for info in infos {
                let currency = stringValue(info["currency"]).trimmingCharacters(in: .whitespaces)
                let total = stringValue(info["total_balance"]).trimmingCharacters(in: .whitespaces)
                let granted = stringValue(info["granted_balance"]).trimmingCharacters(in: .whitespaces)
                let topped = stringValue(info["topped_up_balance"]).trimmingCharacters(in: .whitespaces)
                if total.isEmpty { continue }
                summaryParts.append(money(currency: currency, amount: total))
                detailParts.append("\(currency.isEmpty ? "账户" : currency) · 充值余额 \(money(currency: currency, amount: topped)) · 赠送余额 \(money(currency: currency, amount: granted))")
            }
        }
        if summaryParts.isEmpty {
            let total = stringValue(obj["total_balance"]).trimmingCharacters(in: .whitespaces)
            if !total.isEmpty {
                summaryParts.append(money(currency: stringValue(obj["currency"]), amount: total))
                detailParts.append("DeepSeek 账户余额")
            }
        }
        guard !summaryParts.isEmpty else { throw AIClientError.message("余额接口没有返回余额信息") }
        return AIBalance(available: available, summary: summaryParts.joined(separator: " / "),
                         detail: detailParts.joined(separator: "\n"))
    }

    // MARK: Networking

    private static func normalizedBase(_ raw: String) throws -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { throw AIClientError.message("还没有填写 API 地址") }
        while base.hasSuffix("/") { base.removeLast() }
        return base
    }

    private static func required(_ raw: String, _ error: String) throws -> String {
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { throw AIClientError.message(error) }
        return v
    }

    private static func post(url: URL, key: String, payload: [String: Any], timeout: TimeInterval) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw AIClientError.message("网络请求失败：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else { throw AIClientError.message("没有收到有效响应") }
        guard (200..<300).contains(http.statusCode) else {
            throw AIClientError.message("接口返回 HTTP \(http.statusCode)：\(extractApiError(data))")
        }
        return data
    }

    private static func messageContent(from data: Data, emptyError: String, missingError: String) throws -> String {
        guard let rawObject = try? JSONSerialization.jsonObject(with: data),
              let root = rawObject as? [String: Any] else {
            throw AIClientError.message("接口返回格式异常")
        }
        guard let choices = root["choices"] as? [[String: Any]], !choices.isEmpty else {
            throw AIClientError.message("\(emptyError)：\(shorten(String(data: data, encoding: .utf8) ?? "", 260))")
        }
        guard let message = choices[0]["message"] as? [String: Any] else { throw AIClientError.message(missingError) }
        let content = contentToText(message["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw AIClientError.message("模型返回了空内容，请换一个支持看图的模型再试") }
        return content
    }

    private static func jsonObject(from content: String) throws -> [String: Any] {
        guard let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), start < end else {
            throw AIClientError.message("模型没有按 JSON 格式返回：\(shorten(content, 220))")
        }
        let json = String(content[start...end])
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIClientError.message("模型返回的 JSON 无法解析：\(shorten(content, 220))")
        }
        return obj
    }

    // MARK: Parsing

    private static func parseFood(_ obj: [String: Any]) throws -> AIFoodResult {
        var r = AIFoodResult()
        r.isLabel = false
        r.foodName = firstNonEmpty(obj, ["food_name", "foodName", "food", "name"])
        r.grams = firstNumber(obj, ["estimated_grams", "grams", "gram", "weight_g", "weight"]) ?? Double.nan
        var density = firstNumber(obj, ["kcal_per_100g", "calories_per_100g", "kcalPer100g", "energy_kcal_per_100g"]) ?? Double.nan
        if density.isNaN {
            let total = firstNumber(obj, ["calories_kcal", "calories", "kcal"]) ?? Double.nan
            if total.isFinite, r.grams.isFinite, r.grams > 0 { density = total * 100.0 / r.grams }
        }
        r.kcalPer100g = density
        applyConfidence(&r, obj)
        r.note = stringValue(obj["note"])
        r.densityUnit = "g"
        guard !r.foodName.isEmpty else { throw AIClientError.message("模型没有识别出具体食物名称") }
        guard density.isFinite, density >= 0, density <= 20000 else {
            throw AIClientError.message("模型没有返回有效的每100克热量密度")
        }
        guard r.grams.isFinite, r.grams > 0, r.grams <= 100000 else {
            throw AIClientError.message("模型没有返回有效的估算克重")
        }
        return r
    }

    private static func parseLabel(_ obj: [String: Any]) throws -> AIFoodResult {
        var r = AIFoodResult()
        r.isLabel = true
        r.foodName = firstNonEmpty(obj, ["food_name", "product_name", "name"])
        if r.foodName.isEmpty { r.foodName = "包装食品" }
        applyConfidence(&r, obj)
        r.note = stringValue(obj["note"])
        r.grams = 0
        let energy = firstNumber(obj, ["energy_value", "label_energy", "label_energy_value", "energy"]) ?? Double.nan
        guard energy.isFinite, energy >= 0 else { throw AIClientError.message("营养标签上没有读出有效的能量数值") }
        let unitRaw = firstNonEmpty(obj, ["energy_unit", "label_energy_unit", "unit"])
        let ul = unitRaw.lowercased()
        let isKcal = ul.contains("kcal") || ul.contains("大卡") || ul.contains("千卡")
        let isKj = ul.contains("kj") || ul.contains("千焦") || ul.contains("kilojoule")
        guard isKcal || isKj else { throw AIClientError.message("营养标签能量的单位不是 kJ 或 kcal，无法换算") }
        r.energyValueRaw = energy
        r.energyUnitRaw = isKcal ? "kcal" : "kJ"
        let basisRaw = firstNonEmpty(obj, ["energy_basis", "label_basis", "basis"])
        let basis = basisRaw.lowercased().replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
        let optionalServing = firstNumber(obj, ["serving_size", "serving_size_g", "serving_grams", "serving"]) ?? Double.nan
        let servingUnitRaw = firstNonEmpty(obj, ["serving_unit", "serving_measure"])
        if optionalServing.isFinite && optionalServing > 0 {
            r.servingSize = optionalServing
            let sul = servingUnitRaw.lowercased()
            r.servingUnit = (sul.contains("ml") || sul.contains("毫升")) ? "mL" : "g"
        }
        let rawPer100: Double
        let densityUnit: String
        let basisNorm: String
        if basis.contains("per100g") || basis == "100g" || basis == "per100克" || basis.contains("100克") || basis.contains("100g") {
            rawPer100 = energy
            densityUnit = "g"
            basisNorm = "per100g"
        } else if basis.contains("per100ml") || basis == "100ml" || basis.contains("100毫升") || basis.contains("100ml") {
            rawPer100 = energy
            densityUnit = "mL"
            basisNorm = "per100ml"
        } else if basis.contains("perserving") || basis.contains("serving") || basis.contains("portion") || basis.contains("份") {
            guard optionalServing.isFinite, optionalServing > 0, !servingUnitRaw.isEmpty else {
                throw AIClientError.message("标签只给了每份能量，但没有读清每份是多少克/毫升，请重拍每份规格")
            }
            rawPer100 = energy * 100.0 / optionalServing
            densityUnit = r.servingUnit
            basisNorm = "per_serving"
        } else {
            throw AIClientError.message("营养标签能量的计量基准看不清（每100g/每100mL/每份）")
        }
        r.energyBasisRaw = basisNorm
        r.densityUnit = densityUnit
        let kcal100 = isKcal ? rawPer100 : rawPer100 / 4.184
        guard kcal100.isFinite, kcal100 >= 0, kcal100 <= 20000 else {
            throw AIClientError.message("标签能量换算后超出合理范围")
        }
        r.kcalPer100g = kcal100
        r.labelSummary = buildLabelSummary(r, rawPer100: rawPer100, basisNorm: basisNorm)
        return r
    }

    private static func applyConfidence(_ r: inout AIFoodResult, _ obj: [String: Any]) {
        var c = firstNumber(obj, ["confidence"]) ?? 0
        if !c.isFinite { c = 0 }
        if c > 1 && c <= 100 { c /= 100 }
        c = max(0, min(1, c))
        r.confidence = c
        if c >= 0.8 { r.confidenceLevel = "high" }
        else if c >= 0.5 { r.confidenceLevel = "medium" }
        else { r.confidenceLevel = "low" }
        r.confidenceReason = firstNonEmpty(obj, ["confidence_reason", "confidenceReason", "reason", "why_not_higher"])
        r.improveTip = firstNonEmpty(obj, ["improve_tip", "improveTip", "improvement_tip", "advice", "suggestion"])
    }

    private static func buildLabelSummary(_ r: AIFoodResult, rawPer100: Double, basisNorm: String) -> String {
        var s: String
        if basisNorm == "per_serving" {
            s = "标签原值：每份 \(plain(r.servingSize))\(r.densityUnit) 含 \(plain(r.energyValueRaw)) \(r.energyUnitRaw)"
        } else {
            s = "标签原值：\(plain(r.energyValueRaw)) \(r.energyUnitRaw)/100\(r.densityUnit)"
        }
        s += " → 每100\(r.densityUnit) "
        if r.energyUnitRaw == "kJ" { s += "\(plain(rawPer100)) kJ ≈ " }
        s += "\(fmt1(r.kcalPer100g)) kcal/100\(r.densityUnit)"
        return s
    }

    // MARK: Decoding helpers

    private static func contentToText(_ content: Any?) -> String {
        if let s = content as? String { return s }
        if let arr = content as? [Any] {
            var out = ""
            for part in arr {
                if let d = part as? [String: Any], let t = d["text"] as? String { out += t }
                else if let s = part as? String { out += s }
            }
            return out
        }
        return ""
    }

    private static func stringValue(_ any: Any?, fallbackKey: String? = nil, fallback: String = "") -> String {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return fallback
    }

    private static func firstNonEmpty(_ obj: [String: Any], _ keys: [String]) -> String {
        for k in keys {
            let v = stringValue(obj[k]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty && v.lowercased() != "null" { return v }
        }
        return ""
    }

    private static func firstNumber(_ obj: [String: Any], _ keys: [String]) -> Double? {
        for k in keys {
            guard let raw = obj[k] else { continue }
            if let n = raw as? NSNumber { return n.doubleValue }
            if let s = raw as? String {
                let cleaned = s.filter { "0123456789.-".contains($0) }
                if let v = Double(cleaned) { return v }
            }
        }
        return nil
    }

    private static func extractApiError(_ data: Data) -> String {
        if let rawObject = try? JSONSerialization.jsonObject(with: data),
           let obj = rawObject as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String, !msg.isEmpty { return shorten(msg, 500) }
            if let msg = obj["error"] as? String, !msg.isEmpty { return shorten(msg, 500) }
            if let msg = obj["message"] as? String, !msg.isEmpty { return shorten(msg, 500) }
        }
        return shorten(String(data: data, encoding: .utf8) ?? "", 500)
    }

    private static func money(currency: String, amount: String) -> String {
        let a = amount.isEmpty ? "0.00" : amount
        let c = currency.trimmingCharacters(in: .whitespaces).uppercased()
        if c == "CNY" { return "¥\(a)" }
        if c == "USD" { return "$\(a)" }
        return c.isEmpty ? a : "\(a) \(c)"
    }

    private static func shorten(_ s: String, _ maxLength: Int) -> String {
        let oneLine = s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return oneLine.count <= maxLength ? oneLine : String(oneLine.prefix(maxLength)) + "…"
    }
}
