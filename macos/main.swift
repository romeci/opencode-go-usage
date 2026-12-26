import AppKit
import Foundation
import SQLite3

// Item nativo na barra de menu com o icone oficial do OpenCode (imagem template).
// Clique abre o NSPopover nativo, arredondado, que fecha ao clicar fora ou ao sair com o mouse.
// O conteudo do popover e buscado sem cache a cada abertura: uso do Go + catalogo de modelos.

private struct Service: Decodable {
    let url: String
    let password: String
    let pid: Int?
}

private struct Meter: Decodable {
    let percent: Double
    let limited: Bool
    let resetsAt: Double
}

private struct GoUsage: Decodable {
    let rolling: Meter
    let weekly: Meter
    let monthly: Meter
}

private struct Workspace: Decodable {
    let usageURL: String?
}

private struct Payload: Decodable {
    let workspace: Workspace?
    let go: GoUsage?
}

private struct LimitsResponse: Decodable {
    let data: Payload?
}

// Resposta direta de GET /zen/go/v1/usage (mesmo endpoint que o servidor
// local consulta), usada quando o OpenCode esta fechado.
private struct DirectMeter: Decodable {
    let status: String?
    let percent: Double
}

private struct DirectUsage: Decodable {
    let rolling: DirectMeter
    let weekly: DirectMeter
    let monthly: DirectMeter
}

private struct DirectResponse: Decodable {
    let usage: DirectUsage
}

private func directMeter(_ meter: DirectMeter) -> Meter {
    Meter(percent: meter.percent, limited: meter.status == "rate-limited", resetsAt: 0)
}

// MARK: - Modelos do OpenCode Go

private struct ModelsResponse: Decodable {
    let data: [ModelItem]
}

private struct ModelItem: Decodable {
    let id: String
    let name: String?
    let type: String?
    let cost: ModelCost?
    let limit: ModelLimit?
    let capabilities: ModelCapabilities?
    let go: ModelGo?
    let modalities: ModelModalities?
}

private struct ModelCost: Decodable {
    let text: ModelTextCost?
    let multipliers: [ModelMultiplier]?
}

private struct ModelTextCost: Decodable {
    let input: ModelPrice?
    let output: ModelPrice?
}

private struct ModelPrice: Decodable {
    let price: Double?
    let cache: ModelCache?
}

private struct ModelCache: Decodable {
    let read: Double?
}

private struct ModelMultiplier: Decodable {
    let factor: Double?
}

private struct ModelLimit: Decodable {
    let context: Double?
    let output: Double?
}

private struct ModelGo: Decodable {
    let monthly_usage: MonthlyUsage?
    let training: Bool?
    let zdr: Bool?
    let limited_regions: Bool?
    let featured: Bool?
}

private struct MonthlyUsage: Decodable {
    let go: Double?
}

private struct ModelCapabilities: Decodable {
    let tools: ModelToolCapability?
    let reasoning: ModelReasoning?
    let structured_output: Bool?
}

private struct ModelToolCapability: Decodable {
    let supported: Bool?
}

private struct ModelReasoning: Decodable {
    let supported: Bool?
    let effort: [String]?
}

private struct ModelModalities: Decodable {
    let input: [String]?
    let output: [String]?
}

private struct RankedModel {
    let rank: Int
    let name: String
    let quota: Double
    let input: Double
    let output: Double
    let cache: Double?
    let strength: Double
    let reasoning: Bool
    let efforts: [String]
    let context: Double?
    let structured: Bool
    let featured: Bool
    let maxMultiplier: Double?
}

private struct FreeModel {
    let name: String
    let reasoning: Bool
    let efforts: [String]
    let context: Double?
    let structured: Bool
    let training: Bool
    let zdr: Bool
    let featured: Bool
}

private struct ModelDigest {
    let top: [RankedModel]
    let free: [FreeModel]
    let total: Int
    let fetchedAt: Date
}

private func baseInputPrice(_ model: ModelItem) -> Double {
    model.cost?.text?.input?.price ?? 0
}

private func baseOutputPrice(_ model: ModelItem) -> Double {
    model.cost?.text?.output?.price ?? 0
}

private func cacheReadPrice(_ model: ModelItem) -> Double? {
    model.cost?.text?.input?.cache?.read
}

private func monthlyQuota(_ model: ModelItem) -> Double? {
    guard let quota = model.go?.monthly_usage?.go, quota > 0 else { return nil }
    return quota
}

private func hasTools(_ model: ModelItem) -> Bool {
    model.capabilities?.tools?.supported == true
}

private func hasReasoning(_ model: ModelItem) -> Bool {
    model.capabilities?.reasoning?.supported == true
}

private func efforts(_ model: ModelItem) -> [String] {
    model.capabilities?.reasoning?.effort ?? []
}

// Proxi de "forca" usando apenas o que a API publica: raciocinio, niveis de
// esforco, saida estruturada, janela de contexto, destaque e multimodalidade.
private func capabilityScore(_ model: ModelItem) -> Double {
    var score = 0.0
    if hasReasoning(model) { score += 2.0 }
    score += min(Double(efforts(model).count), 5.0) / 5.0 * 2.0
    if model.capabilities?.structured_output == true { score += 1.0 }
    if (model.limit?.context ?? 0) >= 1_000_000 { score += 1.0 }
    if model.go?.featured == true { score += 0.5 }
    let hasNonTextInput = (model.modalities?.input ?? []).contains { !$0.hasPrefix("text") }
    if hasNonTextInput { score += 0.5 }
    return score
}

// Retorna score de 0..1 por item (1 = melhor posicao), tratando empates pela media.
private func percentileRanks(_ values: [Double], higherIsBetter: Bool) -> [Double] {
    let count = values.count
    guard count > 1 else { return values.map { _ in 1.0 } }
    let sorted = values.enumerated().sorted { lhs, rhs in
        higherIsBetter ? lhs.element > rhs.element : lhs.element < rhs.element
    }
    var result = [Double](repeating: 0, count: count)
    var i = 0
    while i < count {
        var j = i
        while j + 1 < count && abs(sorted[j + 1].element - sorted[i].element) < 1e-12 {
            j += 1
        }
        let averagePosition = Double(i + j) / 2.0
        let score = 1.0 - averagePosition / Double(count - 1)
        for k in i...j {
            result[sorted[k].offset] = score
        }
        i = j + 1
    }
    return result
}

// Ranking dos modelos pagos para o plano Go:
// 35% cota mensal + 15% input + 15% output + 15% cache + 20% capacidade.
// Só entram modelos de chat com ferramentas e raciocínio (modelos "fortes").
private func buildDigest(_ models: [ModelItem]) -> ModelDigest {
    let candidates = models.filter { model in
        guard model.type == "chat" else { return false }
        guard monthlyQuota(model) != nil else { return false }
        guard hasTools(model), hasReasoning(model) else { return false }
        return baseInputPrice(model) > 0 || baseOutputPrice(model) > 0
    }

    let quotas = candidates.map { monthlyQuota($0) ?? 0 }
    let inputs = candidates.map { baseInputPrice($0) }
    let outputs = candidates.map { baseOutputPrice($0) }
    let missingCache = (candidates.compactMap { cacheReadPrice($0) }.max() ?? 1) * 100 + 1
    let caches = candidates.map { cacheReadPrice($0) ?? missingCache }
    let strengths = candidates.map { capabilityScore($0) }

    let quotaRanks = percentileRanks(quotas, higherIsBetter: true)
    let inputRanks = percentileRanks(inputs, higherIsBetter: false)
    let outputRanks = percentileRanks(outputs, higherIsBetter: false)
    let cacheRanks = percentileRanks(caches, higherIsBetter: false)
    let strengthRanks = percentileRanks(strengths, higherIsBetter: true)

    struct Scored {
        let index: Int
        let model: ModelItem
        let quota: Double
        let input: Double
        let output: Double
        let cache: Double?
        let strength: Double
        let score: Double
    }

    let scored: [Scored] = candidates.enumerated().map { index, model in
        let score = 0.35 * quotaRanks[index]
            + 0.15 * inputRanks[index]
            + 0.15 * outputRanks[index]
            + 0.15 * cacheRanks[index]
            + 0.20 * strengthRanks[index]
        return Scored(
            index: index,
            model: model,
            quota: quotas[index],
            input: inputs[index],
            output: outputs[index],
            cache: cacheReadPrice(model),
            strength: strengths[index],
            score: score
        )
    }

    let top = scored.sorted { lhs, rhs in
        if abs(lhs.score - rhs.score) > 1e-9 { return lhs.score > rhs.score }
        if abs(lhs.quota - rhs.quota) > 1e-9 { return lhs.quota > rhs.quota }
        if abs(lhs.input - rhs.input) > 1e-9 { return lhs.input < rhs.input }
        return (lhs.model.name ?? lhs.model.id) < (rhs.model.name ?? rhs.model.id)
    }.prefix(3).enumerated().map { position, item in
        let model = item.model
        let maxMultiplier = (model.cost?.multipliers ?? [])
            .compactMap { $0.factor }
            .max()
        return RankedModel(
            rank: position + 1,
            name: model.name ?? model.id,
            quota: item.quota,
            input: item.input,
            output: item.output,
            cache: item.cache,
            strength: item.strength,
            reasoning: hasReasoning(model),
            efforts: efforts(model),
            context: model.limit?.context,
            structured: model.capabilities?.structured_output == true,
            featured: model.go?.featured == true,
            maxMultiplier: maxMultiplier
        )
    }

    let free = models.filter { model in
        guard model.type == "chat" else { return false }
        return monthlyQuota(model) == nil
            && baseInputPrice(model) <= 0
            && baseOutputPrice(model) <= 0
    }.sorted { lhs, rhs in
        let lhsScore = capabilityScore(lhs)
        let rhsScore = capabilityScore(rhs)
        if abs(lhsScore - rhsScore) > 1e-9 { return lhsScore > rhsScore }
        return (lhs.name ?? lhs.id) < (rhs.name ?? rhs.id)
    }.map { model in
        FreeModel(
            name: model.name ?? model.id,
            reasoning: hasReasoning(model),
            efforts: efforts(model),
            context: model.limit?.context,
            structured: model.capabilities?.structured_output == true,
            training: model.go?.training == true,
            zdr: model.go?.zdr == true,
            featured: model.go?.featured == true
        )
    }

    return ModelDigest(top: top, free: free, total: models.count, fetchedAt: Date())
}

private struct Stats {
    let rolling: Meter
    let weekly: Meter
    let monthly: Meter
    let usageURL: String?

    var meters: [Meter] { [rolling, weekly, monthly] }
    var limited: Bool { meters.contains { $0.limited } }
}

private func resetText(_ milliseconds: Double) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .none
    formatter.timeStyle = .short
    return formatter.string(from: Date(timeIntervalSince1970: milliseconds / 1000))
}

private let priceFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 4
    return formatter
}()

private func formatPrice(_ value: Double?) -> String {
    guard let value else { return "—" }
    if value <= 0 { return "grátis" }
    return "$" + (priceFormatter.string(from: NSNumber(value: value)) ?? String(value))
}

private let clockFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .none
    formatter.timeStyle = .medium
    return formatter
}()

private func formatQuota(_ value: Double) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = 0
    formatter.maximumFractionDigits = 2
    return "$" + (formatter.string(from: NSNumber(value: value)) ?? String(Int(value)))
}

private func formatContext(_ context: Double?) -> String? {
    guard let context, context > 0 else { return nil }
    if context >= 1_000_000 {
        let millions = context / 1_000_000
        if abs(millions.rounded() - millions) < 0.05 {
            return String(format: "%.0fM ctx", millions)
        }
        return String(format: "%.1fM ctx", millions)
    }
    return "\(Int((context / 1000).rounded()))k ctx"
}

private final class BarRow {
    let percent: NSTextField
    let fill: NSView
    let track: NSView
    var width: NSLayoutConstraint
    let reset: NSTextField

    init(percent: NSTextField, fill: NSView, track: NSView, width: NSLayoutConstraint, reset: NSTextField) {
        self.percent = percent
        self.fill = fill
        self.track = track
        self.width = width
        self.reset = reset
    }

    func setPercent(_ value: Int) {
        width.isActive = false
        width = fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: CGFloat(max(0, min(100, value))) / 100)
        width.isActive = true
    }
}

private final class UsageViewController: NSViewController {
    var onOpen: (() -> Void)?
    var onResize: ((NSSize) -> Void)?

    private let contentWidth: CGFloat = 380
    private let innerWidth: CGFloat = 348

    private let root = NSStackView()
    private let titleLabel = NSTextField(labelWithString: "OpenCode Go")
    private var rows: [BarRow] = []
    private let statusLabel = NSTextField(labelWithString: "Carregando uso…")
    private let divider = NSBox()
    private let modelsStack = NSStackView()
    private lazy var openButton: NSButton = {
        let button = NSButton(title: "Abrir uso no Console", target: self, action: #selector(openConsole))
        button.bezelStyle = .rounded
        return button
    }()

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: contentWidth, height: 240))
        // Fundo opaco: o popover nao usa o material glass do macOS.
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        view.layer?.cornerRadius = 12
        view.layer?.masksToBounds = true

        titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .thin)
        statusLabel.textColor = .secondaryLabelColor

        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true

        modelsStack.orientation = .vertical
        modelsStack.alignment = .leading
        modelsStack.spacing = 6
        modelsStack.translatesAutoresizingMaskIntoConstraints = false
        modelsStack.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true

        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(titleLabel)

        for name in ["5h", "Semana", "Mês"] {
            let row = NSStackView()
            row.orientation = .vertical
            row.alignment = .leading
            row.spacing = 3

            let head = NSStackView()
            head.orientation = .horizontal
            let label = NSTextField(labelWithString: name)
            label.font = NSFont.systemFont(ofSize: 11, weight: .thin)
            let percent = NSTextField(labelWithString: "—")
            percent.font = NSFont.systemFont(ofSize: 12, weight: .regular)
            head.addArrangedSubview(label)
            head.addArrangedSubview(percent)

            let track = NSView()
            track.wantsLayer = true
            track.layer?.cornerRadius = 3
            track.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.35).cgColor
            track.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                track.widthAnchor.constraint(equalToConstant: innerWidth),
                track.heightAnchor.constraint(equalToConstant: 6),
            ])

            let fill = NSView()
            fill.wantsLayer = true
            fill.layer?.cornerRadius = 3
            fill.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            fill.translatesAutoresizingMaskIntoConstraints = false
            track.addSubview(fill)
            let width = fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: 0)
            NSLayoutConstraint.activate([
                width,
                fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
                fill.topAnchor.constraint(equalTo: track.topAnchor),
                fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            ])

            let reset = NSTextField(labelWithString: "")
            reset.font = NSFont.systemFont(ofSize: 10, weight: .thin)
            reset.textColor = .secondaryLabelColor

            row.addArrangedSubview(head)
            row.addArrangedSubview(track)
            row.addArrangedSubview(reset)
            root.addArrangedSubview(row)
            rows.append(BarRow(percent: percent, fill: fill, track: track, width: width, reset: reset))
        }

        root.addArrangedSubview(statusLabel)
        root.addArrangedSubview(divider)
        root.addArrangedSubview(modelsStack)
        root.addArrangedSubview(openButton)
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            root.topAnchor.constraint(equalTo: view.topAnchor),
            root.widthAnchor.constraint(equalToConstant: contentWidth),
        ])

        setModelsLoading()
    }

    private func makeLabel(_ text: String, font: NSFont, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private func clearStack(_ stack: NSStackView) {
        for subview in stack.arrangedSubviews {
            stack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
    }

    private func sectionHeader(_ text: String) -> NSTextField {
        makeLabel(text, font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: .secondaryLabelColor)
    }

    private func capabilityText(
        reasoning: Bool,
        efforts: [String],
        context: Double?,
        structured: Bool,
        featured: Bool,
        extra: String? = nil
    ) -> String {
        var parts: [String] = []
        if reasoning {
            parts.append(efforts.isEmpty ? "raciocínio" : "raciocínio \(efforts.count) níveis")
        }
        if let contextText = formatContext(context) {
            parts.append(contextText)
        }
        if structured { parts.append("saída estruturada") }
        if featured { parts.append("destaque") }
        if let extra, !extra.isEmpty { parts.append(extra) }
        return parts.joined(separator: " · ")
    }

    private func makeCard() -> NSStackView {
        let card = NSStackView()
        card.orientation = .vertical
        card.alignment = .leading
        card.spacing = 2
        card.edgeInsets = NSEdgeInsets(top: 7, left: 10, bottom: 7, right: 10)
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        card.layer?.cornerRadius = 7
        card.translatesAutoresizingMaskIntoConstraints = false
        card.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true
        return card
    }

    private func makeRankedCard(_ model: RankedModel) -> NSView {
        let card = makeCard()

        let titleText = NSMutableAttributedString(
            string: "\(model.rank)  ",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor.controlAccentColor,
            ]
        )
        titleText.append(NSAttributedString(
            string: model.name,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
                .foregroundColor: NSColor.labelColor,
            ]
        ))
        let nameLabel = NSTextField(labelWithString: "")
        nameLabel.attributedStringValue = titleText
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.maximumNumberOfLines = 1
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let priceText = "Cota \(formatQuota(model.quota))/mês · in \(formatPrice(model.input)) · out \(formatPrice(model.output)) · cache \(formatPrice(model.cache))"
        let priceLabel = makeLabel(
            priceText,
            font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular),
            color: .secondaryLabelColor
        )

        let multiplierText: String? = {
            guard let multiplier = model.maxMultiplier, multiplier > 1 else { return nil }
            let value = multiplier.rounded() == multiplier ? String(format: "%.0f", multiplier) : String(format: "%.1f", multiplier)
            return "até \(value)x em horário de pico"
        }()
        let featureLabel = makeLabel(
            capabilityText(
                reasoning: model.reasoning,
                efforts: model.efforts,
                context: model.context,
                structured: model.structured,
                featured: model.featured,
                extra: multiplierText
            ),
            font: NSFont.systemFont(ofSize: 10.5, weight: .light),
            color: .secondaryLabelColor
        )

        card.addArrangedSubview(nameLabel)
        card.addArrangedSubview(priceLabel)
        card.addArrangedSubview(featureLabel)
        return card
    }

    private func makeFreeRow(_ model: FreeModel) -> NSView {
        let row = NSStackView()
        row.orientation = .vertical
        row.alignment = .leading
        row.spacing = 1
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: innerWidth).isActive = true

        let nameLabel = makeLabel(model.name, font: NSFont.systemFont(ofSize: 12, weight: .regular))
        let privacy = model.training ? "treina com seus dados" : "não treina"
        let metaLabel = makeLabel(
            capabilityText(
                reasoning: model.reasoning,
                efforts: model.efforts,
                context: model.context,
                structured: model.structured,
                featured: model.featured,
                extra: privacy
            ),
            font: NSFont.systemFont(ofSize: 10.5, weight: .light),
            color: .secondaryLabelColor
        )
        row.addArrangedSubview(nameLabel)
        row.addArrangedSubview(metaLabel)
        return row
    }

    private func rebuildModels(_ body: (NSStackView) -> Void) {
        clearStack(modelsStack)
        body(modelsStack)
        resize()
    }

    func setModelsLoading() {
        rebuildModels { stack in
            stack.addArrangedSubview(makeLabel(
                "Carregando modelos em tempo real…",
                font: NSFont.systemFont(ofSize: 11, weight: .thin),
                color: .secondaryLabelColor
            ))
        }
    }

    func setModelsUnavailable() {
        rebuildModels { stack in
            stack.addArrangedSubview(makeLabel(
                "Não foi possível carregar os modelos agora.",
                font: NSFont.systemFont(ofSize: 11, weight: .thin),
                color: .secondaryLabelColor
            ))
        }
    }

    func beginOpen() {
        statusLabel.stringValue = "Atualizando…"
        setModelsLoading()
    }

    func update(_ stats: Stats) {
        for (index, meter) in stats.meters.enumerated() where index < rows.count {
            let percent = Int(meter.percent.rounded())
            rows[index].percent.stringValue = "\(percent)%"
            rows[index].setPercent(percent)
            rows[index].reset.stringValue = "Reseta às \(resetText(meter.resetsAt))"
        }
        statusLabel.stringValue = stats.limited ? "Limite atingido em uma das janelas" : "Atualizado agora"
    }

    func setUnavailable() {
        for row in rows {
            row.percent.stringValue = "—"
            row.setPercent(0)
            row.reset.stringValue = ""
        }
        statusLabel.stringValue = "Servidor do OpenCode indisponível"
    }

    func updateModels(_ digest: ModelDigest) {
        rebuildModels { stack in
            stack.addArrangedSubview(sectionHeader("Top 3 por custo-benefício"))

            if digest.top.isEmpty {
                stack.addArrangedSubview(makeLabel(
                    "Nenhum modelo pago compatível encontrado.",
                    font: NSFont.systemFont(ofSize: 11, weight: .thin),
                    color: .secondaryLabelColor
                ))
            } else {
                for model in digest.top {
                    stack.addArrangedSubview(makeRankedCard(model))
                }
            }

            stack.addArrangedSubview(sectionHeader("Modelos grátis"))

            if digest.free.isEmpty {
                stack.addArrangedSubview(makeLabel(
                    "Nenhum modelo grátis disponível agora.",
                    font: NSFont.systemFont(ofSize: 11, weight: .thin),
                    color: .secondaryLabelColor
                ))
            } else {
                for model in digest.free {
                    stack.addArrangedSubview(makeFreeRow(model))
                }
            }

            stack.addArrangedSubview(makeLabel(
                "API Go · \(digest.total) modelos lidos · atualizado às \(clockFormatter.string(from: digest.fetchedAt))",
                font: NSFont.systemFont(ofSize: 10, weight: .regular),
                color: .secondaryLabelColor
            ))
            stack.addArrangedSubview(makeLabel(
                "Dados exclusivamente da API a cada abertura · ranking por cota, preços e capacidade · USD/1M tokens",
                font: NSFont.systemFont(ofSize: 9.5, weight: .thin),
                color: .tertiaryLabelColor
            ))
        }
    }

    private func resize() {
        view.layoutSubtreeIfNeeded()
        let fitted = root.fittingSize.height
        let height = max(140, ceil(fitted > 100 ? fitted : 560))
        let size = NSSize(width: contentWidth, height: height)
        view.setFrameSize(size)
        preferredContentSize = size
        onResize?(size)
    }

    @objc private func openConsole() {
        onOpen?()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private var popover: NSPopover!
    private var content: UsageViewController!
    private var stats: Stats?
    private var timer: Timer?
    private var moveMonitor: Any?
    private var leaveTimer: Timer?
    private var usageTask: URLSessionDataTask?
    private var modelsTask: URLSessionDataTask?

    private let networkSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            // Imagem template: o macOS desenha os contornos no tema da barra.
            let icon = NSImage(named: "opencode")
            icon?.isTemplate = true
            button.image = icon
            button.imageScaling = .scaleProportionallyDown
            button.target = self
            button.action = #selector(togglePopover)
            button.toolTip = "OpenCode Go — clique para ver o uso"
        }

        content = UsageViewController()
        content.onOpen = { [weak self] in self?.openConsole() }
        content.onResize = { [weak self] size in self?.popover?.contentSize = size }
        _ = content.view // carrega a view e cria os campos de texto antes de qualquer update()
        popover = NSPopover()
        popover.behavior = .transient // fecha ao clicar fora
        popover.contentViewController = content
        popover.contentSize = content.view.frame.size

        refreshUsage(silent: false)
        timer = Timer.scheduledTimer(timeInterval: 30, target: self, selector: #selector(timerTick), userInfo: nil, repeats: true)
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        usageTask?.cancel()
        modelsTask?.cancel()
        cleanup()
    }

    @objc private func timerTick() {
        refreshUsage(silent: true)
        if popover.isShown {
            refreshModels(silent: true)
        }
    }

    private func service() -> Service? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [
            home + "/.local/state/opencode/service.json",
            home + "/.config/opencode/service.json",
        ]
        for path in paths {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { continue }
            if let service = try? JSONDecoder().decode(Service.self, from: data) {
                return service
            }
        }
        return nil
    }

    private func applyStats(_ stats: Stats) {
        self.stats = stats
        self.content.update(stats)
        self.item.button?.toolTip = "5h \(Int(stats.rolling.percent.rounded()))% · Semana \(Int(stats.weekly.percent.rounded()))% · Mês \(Int(stats.monthly.percent.rounded()))%"
    }

    private func markUnavailable(silent: Bool) {
        DispatchQueue.main.async {
            if silent, let existing = self.stats {
                self.content.update(existing)
                return
            }
            self.content.setUnavailable()
            self.item.button?.toolTip = "OpenCode Go — servidor indisponível"
        }
    }

    // Credencial OAuth do Console gravada pelo OpenCode em
    // ~/.local/share/opencode/opencode.db (tabela credential, integracao
    // "opencode" ativa). Leitura pontual read-only, sem processo extra.
    private func consoleCredential() -> (access: String, orgID: String, server: String)? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = home + "/.local/share/opencode/opencode.db"
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 2000)
        let sql = "SELECT value FROM credential WHERE integration_id = 'opencode' AND active = 1 LIMIT 1"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let cs = sqlite3_column_text(stmt, 0),
              let obj = try? JSONSerialization.jsonObject(with: Data(String(cString: cs).utf8)) as? [String: Any],
              let access = obj["access"] as? String, !access.isEmpty
        else {
            return nil
        }
        let metadata = obj["metadata"] as? [String: Any]
        return (
            access: access,
            orgID: metadata?["orgID"] as? String ?? "",
            server: metadata?["server"] as? String ?? "https://opencode.ai/console"
        )
    }

    // Caminho leve sem o OpenCode: um GET HTTPS direto ao mesmo endpoint que
    // o servidor local usa (/zen/go/v1/usage), com o token ja armazenado.
    // Nenhum servidor headless e iniciado; nenhum processo fica rodando.
    private func refreshDirect(silent: Bool) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self, let cred = self.consoleCredential() else {
                self?.markUnavailable(silent: silent)
                return
            }
            let origin: String
            if let comps = URLComponents(string: cred.server), let scheme = comps.scheme, let host = comps.host {
                origin = "\(scheme)://\(host)"
            } else {
                origin = "https://opencode.ai"
            }
            guard let url = URL(string: origin + "/zen/go/v1/usage") else {
                self.markUnavailable(silent: silent)
                return
            }
            var request = URLRequest(
                url: url,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 15
            )
            request.setValue("Bearer " + cred.access, forHTTPHeaderField: "Authorization")
            if !cred.orgID.isEmpty {
                request.setValue(cred.orgID, forHTTPHeaderField: "x-opencode-org-id")
            }
            // Sem User-Agent a CDN responde 403 (erro 1010); o servidor usa este.
            request.setValue("opencode/2.6.7", forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let semaphore = DispatchSemaphore(value: 0)
            var decoded: DirectResponse?
            let task = self.networkSession.dataTask(with: request) { data, _, _ in
                if let data {
                    decoded = try? JSONDecoder().decode(DirectResponse.self, from: data)
                }
                semaphore.signal()
            }
            task.resume()
            _ = semaphore.wait(timeout: .now() + 16)
            guard let decoded else {
                self.markUnavailable(silent: silent)
                return
            }
            let usageURL = cred.orgID.isEmpty ? nil : "\(cred.server)/\(cred.orgID)/activity/overview"
            let stats = Stats(
                rolling: directMeter(decoded.usage.rolling),
                weekly: directMeter(decoded.usage.weekly),
                monthly: directMeter(decoded.usage.monthly),
                usageURL: usageURL
            )
            DispatchQueue.main.async { [weak self] in
                self?.applyStats(stats)
            }
        }
    }

    private func serviceAlive(_ service: Service) -> Bool {
        guard let pid = service.pid, pid > 0 else { return false }
        return kill(pid_t(pid), 0) == 0
    }

    private func refreshUsage(silent: Bool) {
        usageTask?.cancel()

        // Servidor local vivo: caminho atual, sem tocar na rede externa.
        guard let service = service(), serviceAlive(service), let base = URL(string: service.url) else {
            refreshDirect(silent: silent)
            return
        }

        var request = URLRequest(
            url: base.appendingPathComponent("/api/experimental/usage/limits"),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        let token = Data(("opencode:" + service.password).utf8).base64EncodedString()
        request.setValue("Basic " + token, forHTTPHeaderField: "Authorization")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")

        let task = networkSession.dataTask(with: request) { [weak self] data, _, error in
            guard let self else { return }
            if let error = error as NSError?, error.code == NSURLErrorCancelled { return }

            guard let data,
                  let decoded = try? JSONDecoder().decode(LimitsResponse.self, from: data),
                  let info = decoded.data, let go = info.go else {
                self.refreshDirect(silent: silent)
                return
            }

            let stats = Stats(
                rolling: go.rolling,
                weekly: go.weekly,
                monthly: go.monthly,
                usageURL: info.workspace?.usageURL
            )
            DispatchQueue.main.async { [weak self] in
                self?.applyStats(stats)
            }
        }
        usageTask = task
        task.resume()
    }

    private func refreshModels(silent: Bool) {
        modelsTask?.cancel()

        if !silent {
            content.setModelsLoading()
        }

        // Query string com timestamp evita qualquer cache de CDN/proxy.
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        guard let url = URL(string: "https://opencode.ai/inference/go/v1/models?_=\(stamp)") else {
            content.setModelsUnavailable()
            return
        }

        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("OpenCode-Go-Usage/2.0", forHTTPHeaderField: "User-Agent")

        let task = networkSession.dataTask(with: request) { [weak self] data, _, error in
            guard let self else { return }
            if let error = error as NSError?, error.code == NSURLErrorCancelled { return }

            guard let data,
                  let decoded = try? JSONDecoder().decode(ModelsResponse.self, from: data) else {
                DispatchQueue.main.async {
                    // Sem fallback: se a API falhar, limpa a lista em vez de manter dados antigos.
                    self.content.setModelsUnavailable()
                }
                return
            }

            let digest = buildDigest(decoded.data)
            DispatchQueue.main.async {
                self.content.updateModels(digest)
            }
        }
        modelsTask = task
        task.resume()
    }

    private func pointerInside(point: NSPoint) -> Bool {
        if let window = popover.contentViewController?.view.window, window.frame.contains(point) { return true }
        if let button = item.button, let window = button.window,
           window.convertToScreen(button.bounds).contains(point) { return true }
        return false
    }

    @objc private func togglePopover() {
        if popover.isShown {
            closePopover()
            return
        }
        if let button = item.button {
            content.beginOpen()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Remove o realce branco do item enquanto o popover esta aberto.
            button.highlight(false)
            button.cell?.isHighlighted = false
        }
        // Sempre busca dados novos ao abrir; nada de cache entre aberturas.
        refreshUsage(silent: true)
        refreshModels(silent: false)
        installMoveMonitor()
    }

    // Só fecha quando o ponteiro ficar fora do popover E do ícone por 0,4 s.
    // Movimentos dentro do painel ou a caminho dele cancelam o timer.
    private func installMoveMonitor() {
        cleanup()
        moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            guard let self, self.popover.isShown else { return }
            let inside = self.pointerInside(point: NSEvent.mouseLocation)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if inside {
                    self.leaveTimer?.invalidate()
                    self.leaveTimer = nil
                } else if self.leaveTimer == nil {
                    self.leaveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                        guard let self else { return }
                        if !self.pointerInside(point: NSEvent.mouseLocation) {
                            self.closePopover()
                        }
                        self.leaveTimer = nil
                    }
                }
            }
        }
    }

    private func closePopover() {
        popover.close()
        cleanup()
    }

    private func cleanup() {
        if let moveMonitor {
            NSEvent.removeMonitor(moveMonitor)
            self.moveMonitor = nil
        }
        leaveTimer?.invalidate()
        leaveTimer = nil
    }

    @objc private func openConsole() {
        let url = stats?.usageURL ?? "https://opencode.ai/console"
        if let target = URL(string: url) {
            NSWorkspace.shared.open(target)
            closePopover()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
