# OpenCode Go Usage — Medidor na barra de status

Plugin de **Desktop** para o [OpenCode](https://opencode.ai) que mostra o uso da assinatura **OpenCode Go** (5 horas, semanal e mensal) na **barra de status inferior**, sem precisar de API key: os dados vêm da própria sessão do Console do app.

Fork de `atlasmarkz/opencode-usage-meter`, reescrito para a API de **GUI plugins Psychoscript** do OpenCode v2.6.6 (contract 1.22). Não usa mais Electron, SolidJS, Vite nem build.

```
5h 66% · Semana 12% · Mês 3%
```

Se alguma janela atingiu o limite, o texto ganha `· limite atingido`. Clicar na linha abre a página de uso do Console no navegador do sistema.

## Requisitos

- OpenCode Desktop **v2.6.0 ou superior** (testado na v2.6.6).
- Login no OpenCode Console e assinatura Go ativa.
- Funciona apenas no Desktop — TUI/CLI não exibem o plugin.

## Instalação

Este repositório é um plugin local. Adicione o **caminho absoluto da pasta** ao array `plugins` em `~/.config/opencode/opencode.json`:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "plugins": ["/Users/dev/www/opencode-go-usage"]
}
```

O Desktop recarrega plugins automaticamente após a mudança. Depois, em **Settings → Extensions → Plugins**, confirme que **Go Usage Meter** está habilitado e aprove a permissão `network` (necessária para consultar os limites no servidor local).

Para desativar sem apagar o config, use `"-go-usage-meter"` no array de plugins.

> Se você tinha a versão antiga do npm (`opencode-usage-meter`) instalada, remova-a primeiro com `opencode plugin remove opencode-usage-meter` — não use as duas ao mesmo tempo.

## Barra de menu do macOS (app nativo)

Além do plugin para o Desktop, o repo inclui um app **100% nativo** (AppKit / `NSStatusItem`, Swift) que mostra o mesmo uso diretamente na **barra de menu do macOS**, com a mesma tipografia: rótulos finos (5h / Semana / Mês) e números em destaque.

```sh
macos/build.sh                              # compila e instala em ~/Applications
open "$HOME/Applications/OpenCode Go Usage.app"
```

O app lê URL e senha do servidor local em `~/.local/state/opencode/service.json`, consulta `/api/experimental/usage/limits` a cada 30 s, não aparece no Dock (`LSUIElement`) e abre a página de uso do Console ao clicar. Requer o OpenCode Desktop rodando (o servidor local precisa estar ativo).

## Como funciona

- Consulta `GET /api/experimental/usage/limits` no servidor local — **o mesmo endpoint usado pelo comando nativo `/usage`**.
- Atualiza a cada **30 segundos**, com uma única requisição em voo por vez e timeout de 15 s.
- Usa a autenticação do Console já presente no app; nenhuma chave é lida ou armazenada pelo plugin.
- A linha aparece no slot `window.bottom`, alinhada à direita, em texto pequeno e discreto.

### Estados exibidos

| Texto | Significado |
| --- | --- |
| `5h … · Semana … · Mês …` | Dados carregados |
| `… · limite atingido` | Pelo menos uma janela (5h/semanal/mensal) está esgotada |
| `… · desatualizado` | A última consulta falhou; o último valor válido é mantido |
| `Carregando uso…` | Primeira consulta ainda em andamento |
| `Entre no OpenCode Console para ver o uso` | Sem login no Console |
| `Plano Go não ativo` | Logado, mas o workspace não tem assinatura Go |
| `Uso indisponível` | Falha na consulta e não há valor anterior |

## Estrutura

```
plugin.toml          manifest Psychoscript (id, contract, capabilities)
init.js              window half: consulta, estado e slot na barra de status
usage.js             parsing/sumarização da resposta (testável)
locales/             en.json, pt-BR.json, zh-Hans.json
macos/main.swift     app nativo (NSStatusItem) para a barra de menu do macOS
macos/build.sh       compila e instala o .app em ~/Applications
test/usage.test.js   testes com node --test
```

O texto é traduzido via `I18n.T()` com catálogos em `locales/<idioma>.json`. Os rótulos (`window5h`, `week`, `month`) são renderizados com fonte fina (peso 200, 10 pt) e os números/% com 12 pt e peso normal, usando `ui.rich` com segmentos separados. Para adicionar um idioma, crie o arquivo com as mesmas chaves (`window5h`, `week`, `month`, `limited`, `openConsole`, `loading`, `signedOut`, `noPlan`, `failed`, `stale`).

## Desenvolvimento

Não há etapa de build: edite `init.js` / `usage.js` e recarregue o plugin no Desktop.

```sh
npm test       # testes do parser (node --test)
```

---

# English summary

A GUI-only OpenCode Desktop plugin (v2.6.6+, Psychoscript) that shows OpenCode Go usage — 5-hour, weekly and monthly — in the bottom status bar, without an API key. It queries the local server's `/api/experimental/usage/limits` (the same endpoint behind `/usage`) every 30 seconds and opens the Console usage page on click. Install by adding the absolute folder path to `plugins` in `~/.config/opencode/opencode.json`, then approve the `network` capability under Settings → Extensions → Plugins. No build step; run `bun test` for the parser tests.

Licença: MIT · Autor do fork: romeci.
