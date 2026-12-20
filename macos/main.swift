import AppKit
import Foundation

// Item nativo na barra de menu do macOS com o icone oficial do OpenCode.
// Clique abre um popover com os limites de uso do OpenCode Go.

private struct Service: Decodable {
    let url: String
    let password: String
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

private final class UsageViewController: NSViewController {
    var onOpen: (() -> Void)?

    private let titleLabel = NSTextField(labelWithString: "OpenCode Go")
    private var rows: [(percent: NSTextField, bar: NSProgressIndicator, reset: NSTextField)] = []
    private let statusLabel = NSTextField(labelWithString: "Carregando uso…")
    private lazy var openButton: NSButton = {
        let button = NSButton(title: "Abrir uso no Console", target: self, action: #selector(openConsole))
        button.bezelStyle = .rounded
        return button
    }()

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 238))

        titleLabel.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .thin)
        statusLabel.textColor = .secondaryLabelColor

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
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

            let bar = NSProgressIndicator()
            bar.style = .bar
            bar.minValue = 0
            bar.maxValue = 100
            bar.doubleValue = 0
            bar.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                bar.widthAnchor.constraint(equalToConstant: 264),
                bar.heightAnchor.constraint(equalToConstant: 6),
            ])

            let reset = NSTextField(labelWithString: "")
            reset.font = NSFont.systemFont(ofSize: 10, weight: .thin)
            reset.textColor = .secondaryLabelColor

            row.addArrangedSubview(head)
            row.addArrangedSubview(bar)
            row.addArrangedSubview(reset)
            root.addArrangedSubview(row)
            rows.append((percent, bar, reset))
        }

        root.addArrangedSubview(statusLabel)
        root.addArrangedSubview(openButton)
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            root.topAnchor.constraint(equalTo: view.topAnchor),
            root.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
        ])
    }

    func update(_ stats: Stats) {
        for (index, meter) in stats.meters.enumerated() where index < rows.count {
            let percent = Int(meter.percent.rounded())
            rows[index].percent.stringValue = "\(percent)%"
            rows[index].bar.doubleValue = Double(percent)
            rows[index].reset.stringValue = "Reseta às \(resetText(meter.resetsAt))"
        }
        statusLabel.stringValue = stats.limited ? "Limite atingido em uma das janelas" : "Atualizado agora"
    }

    func setUnavailable() {
        for row in rows {
            row.percent.stringValue = "—"
            row.bar.doubleValue = 0
            row.reset.stringValue = ""
        }
        statusLabel.stringValue = "Servidor do OpenCode indisponível"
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
    private var inflight = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            // Template image (HIG da Apple): contornos pretos, o sistema pinta de branco/cinza conforme o tema.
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
        popover = NSPopover()
        // Fecha sozinho quando o mouse sai do popover ou do item na barra.
        popover.behavior = .semitransient
        popover.contentViewController = content
        popover.contentSize = content.view.frame.size

        refresh()
        timer = Timer.scheduledTimer(timeInterval: 30, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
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

    @objc private func refresh() {
        if inflight { return }
        inflight = true
        defer { inflight = false }

        guard let service = service(), let base = URL(string: service.url) else {
            DispatchQueue.main.async {
                self.content.setUnavailable()
                self.item.button?.toolTip = "OpenCode Go — servidor indisponível"
            }
            return
        }
        var request = URLRequest(
            url: base.appendingPathComponent("/api/experimental/usage/limits"),
            timeoutInterval: 15
        )
        let token = Data(("opencode:" + service.password).utf8).base64EncodedString()
        request.setValue("Basic " + token, forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let self, let data,
                  let decoded = try? JSONDecoder().decode(LimitsResponse.self, from: data),
                  let info = decoded.data, let go = info.go else {
                DispatchQueue.main.async {
                    self?.content.setUnavailable()
                    self?.item.button?.toolTip = "OpenCode Go — servidor indisponível"
                }
                return
            }
            let stats = Stats(
                rolling: go.rolling,
                weekly: go.weekly,
                monthly: go.monthly,
                usageURL: info.workspace?.usageURL
            )
            DispatchQueue.main.async {
                self.stats = stats
                self.content.update(stats)
                self.item.button?.toolTip = "5h \(Int(go.rolling.percent.rounded()))% · Semana \(Int(go.weekly.percent.rounded()))% · Mês \(Int(go.monthly.percent.rounded()))%"
            }
        }.resume()
    }

    @objc private func togglePopover() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.close()
        } else {
            if let stats {
                content.update(stats)
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Evita o realce branco padrao do NSStatusItem enquanto o popover esta aberto.
            button.highlight(false)
            button.cell?.isHighlighted = false
        }
    }

    @objc private func openConsole() {
        let url = stats?.usageURL ?? "https://opencode.ai/console"
        if let target = URL(string: url) {
            NSWorkspace.shared.open(target)
            popover.close()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
