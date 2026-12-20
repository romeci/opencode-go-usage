const { test } = require("node:test");
const assert = require("node:assert/strict");
const { parseInfo, summarize } = require("../usage.js");

const info = () => ({
  workspace: { id: "w1", name: "romeci", usageURL: "https://opencode.ai/console" },
  go: {
    rolling: { percent: 66, limited: false, resetsAt: 1 },
    weekly: { percent: 12.4, limited: false, resetsAt: 2 },
    monthly: { percent: 3, limited: true, resetsAt: 3 },
  },
});

test("parseInfo lê o payload direto e o embrulhado em data", () => {
  assert.equal(parseInfo(info())?.go?.rolling.percent, 66);
  assert.equal(parseInfo({ data: info() })?.workspace.usageURL, "https://opencode.ai/console");
});

test("parseInfo rejeita respostas sem workspace (signed out)", () => {
  assert.equal(parseInfo(null), null);
  assert.equal(parseInfo({ data: null }), null);
  assert.equal(parseInfo({ workspace: {} }), null);
});

test("summarize arredonda, limita a 0..100 e detecta limite", () => {
  assert.deepEqual(summarize(parseInfo(info())), {
    rolling: 66,
    weekly: 12,
    monthly: 3,
    limited: true,
    usageURL: "https://opencode.ai/console",
  });
});

test("summarize devolve null quando não há plano Go", () => {
  assert.equal(summarize({ workspace: { usageURL: "x" }, go: null }), null);
});
