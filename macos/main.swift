import AppKit
import Foundation

// Item nativo na barra de menu com o icone oficial do OpenCode (imagem template).
// Clique abre o NSPopover nativo, arredondado, que fecha ao clicar fora ou ao sair com o mouse.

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

    private let titleLabel = NSTextField(labelWithString: "OpenCode Go")
    private var rows: [BarRow] = []
    private let statusLabel = NSTextField(labelWithString: "Carregando uso…")
    private lazy var openButton: NSButton = {
        let button = NSButton(title: "Abrir uso no Console", target: self, action: #selector(openConsole))
        button.bezelStyle = .rounded
        return button
    }()

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 238))
        // Fundo opaco: o popover nao usa o material glass do macOS.
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        view.layer?.cornerRadius = 12
        view.layer?.masksToBounds = true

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

            let track = NSView()
            track.wantsLayer = true
            track.layer?.cornerRadius = 3
            track.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.35).cgColor
            track.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                track.widthAnchor.constraint(equalToConstant: 264),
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
    private var moveMonitor: Any?
    private var leaveTimer: Timer?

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
        _ = content.view // carrega a view e cria os campos de texto antes de qualquer update()
        popover = NSPopover()
        popover.behavior = .transient // fecha ao clicar fora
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
        cleanup()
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
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Remove o realce branco do item enquanto o popover esta aberto.
            button.highlight(false)
            button.cell?.isHighlighted = false
        }
        // Atualiza depois de mostrar: garante que a view ja esta montada.
        if let stats {
            content.update(stats)
        }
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
