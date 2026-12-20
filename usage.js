// Parsing e sumarização da resposta de /api/experimental/usage/limits.
// Mantido sem dependências para poder ser testado com `bun test`.

const clamp = (meter) => {
  const value = typeof meter?.percent === "number" ? meter.percent : 0;
  return Math.max(0, Math.min(100, Math.round(value)));
};

function parseInfo(raw) {
  if (!raw || typeof raw !== "object") return null;
  // O servidor pode devolver o payload diretamente ou embrulhado em `data`.
  const value = raw.workspace == null && raw.data && typeof raw.data === "object" ? raw.data : raw;
  const workspace = value.workspace;
  if (!workspace || typeof workspace !== "object" || typeof workspace.usageURL !== "string") return null;

  let go = null;
  if (value.go && typeof value.go === "object") {
    const { rolling, weekly, monthly } = value.go;
    if ([rolling, weekly, monthly].every((m) => m && typeof m.percent === "number" && typeof m.limited === "boolean")) {
      go = { rolling, weekly, monthly };
    }
  }
  return {
    workspace: {
      name: typeof workspace.name === "string" ? workspace.name : null,
      usageURL: workspace.usageURL,
    },
    go,
  };
}

function summarize(info) {
  if (!info?.go) return null;
  const { rolling, weekly, monthly } = info.go;
  return {
    rolling: clamp(rolling),
    weekly: clamp(weekly),
    monthly: clamp(monthly),
    limited: Boolean(rolling.limited || weekly.limited || monthly.limited),
    usageURL: info.workspace.usageURL,
  };
}

module.exports = { parseInfo, summarize, clamp };
