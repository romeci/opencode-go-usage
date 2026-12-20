// Medidor de uso do OpenCode Go na barra de status do OpenCode Desktop.
// Plugin Psychoscript (zero-build): carregado pelo host, não por Node.
// Fonte dos dados: GET /api/experimental/usage/limits (o mesmo endpoint dos comandos /usage).

const plugin = require("@opencode/plugin");
const ui = require("@opencode/ui");
const { parseInfo, summarize } = require("./usage.js");

const REFRESH_MS = 30_000;
const TIMEOUT_S = 15;

// Estilos compartilhados: objetos congelados são decodificados uma vez pelo host.
// Títulos (5h / Semana / Mês): finos e menores. Números e %: peso e tamanho normais.
const THIN = Object.freeze({ weight: 200, size: 10 });
const VALUE = Object.freeze({ size: 12 });
const LABEL = Object.freeze({ size: 11, color: "text-muted", noWrap: true });
const ROW = Object.freeze({
  key: "go-usage-meter-row",
  w: "full",
  justify: "center",
  px: 6,
  pt: 2,
  pb: 6,
});

function usageSegments(summary, state, I18n) {
  const sep = { text: " · ", ...THIN };
  const items = [
    { text: I18n.T("window5h") + " ", ...THIN },
    { text: String(summary.rolling) + "%", ...VALUE },
    { ...sep },
    { text: I18n.T("week") + " ", ...THIN },
    { text: String(summary.weekly) + "%", ...VALUE },
    { ...sep },
    { text: I18n.T("month") + " ", ...THIN },
    { text: String(summary.monthly) + "%", ...VALUE },
  ];
  if (summary.limited) items.push({ text: " · " + I18n.T("limited"), ...THIN });
  if (state === "stale") items.push({ text: " · " + I18n.T("stale"), ...THIN });
  return items;
}

module.exports = plugin.defineWindow((ctx) => {
  const I18n = ctx.GetService("I18n");
  const Server = ctx.GetService("Server");
  const System = ctx.GetService("System");
  const Composer = ctx.GetService("Composer");

  const changed = ctx.CreateSignal();
  let data = null;
  let state = "loading";
  let error = "";
  let inflight = false;
  let timer = null;

  function publish(nextState, nextData, nextError) {
    state = nextState;
    data = nextData;
    error = nextError || "";
    changed.Fire();
  }

  async function refresh() {
    if (inflight) return;
    inflight = true;
    try {
      if (!Server.IsLive()) {
        publish("signedOut", null, "");
        return;
      }
      const directory = Composer.Directory();
      const path =
        "/api/experimental/usage/limits" +
        (directory ? "?location%5Bdirectory%5D=" + Server.EncodeUri(directory) : "");
      const res = await Server.RequestAsync("GET", path, null, { timeout: TIMEOUT_S });
      if (!res.ok) throw new Error("HTTP " + res.status + (res.error ? ": " + res.error : ""));
      const info = parseInfo(res.json);
      if (!info) {
        // 200 com corpo nulo significa "sem Console conectado".
        publish("signedOut", null, "");
      } else if (!info.go) {
        publish("noPlan", null, "");
      } else {
        publish("ready", info, "");
      }
    } catch (cause) {
      // Mantém o último valor válido e marca como desatualizado.
      publish(data ? "stale" : "failed", data, String(cause));
    } finally {
      inflight = false;
    }
  }

  void refresh();
  timer = setInterval(() => void refresh(), REFRESH_MS);
  ctx.Disposing.Once(() => {
    if (timer != null) clearInterval(timer);
  });

  ctx.AddSlot({
    id: "go-usage-meter",
    at: "window.bottom",
    render: (v) =>
      v.Memo("go-usage-meter", changed.Version() + ":" + I18n.Locale().id, () => {
        const summary = data ? summarize(data) : null;
        if (!summary || (state !== "ready" && state !== "stale")) {
          return ui.row(ROW, [ui.text(I18n.T(state), { ...THIN, color: "text-muted", noWrap: true })]);
        }
        return ui.row(
          {
            ...ROW,
            onPress: () => System.OpenExternal(summary.usageURL),
            help: state === "stale" ? error : I18n.T("openConsole"),
          },
          [ui.rich(usageSegments(summary, state, I18n), LABEL)],
        );
      }),
  });
});
