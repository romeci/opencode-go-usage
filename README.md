# OpenCode Go Usage — medidor do OpenCode Go

Mostra o uso da assinatura **OpenCode Go** (5 horas, semanal e mensal) sem API key: com o OpenCode aberto, os dados vêm do servidor local dele; com o OpenCode fechado, o app nativo consulta diretamente `GET https://opencode.ai/zen/go/v1/usage` com o token OAuth já armazenado localmente (**sem servidor headless e sem processo extra rodando**), autenticado com a sessão do Console.

Fork de `atlasmarkz/opencode-usage-meter`, reescrito para a API **Psychoscript** do OpenCode v2.6.6 (contract 1.22). Existe em **duas formas**, que podem rodar juntas:

| Modo | Onde aparece | Código | Como instalar |
| --- | --- | --- | --- |
| **Plugin do Desktop** | barra inferior da janela do OpenCode | `init.js` + `plugin.toml` | path local no `opencode.json` |
| **App nativo macOS** | ícone oficial do OpenCode na barra de menu (canto superior direito) | `macos/main.swift` + `macos/assets/` | `macos/build.sh` |

```
5h 66% · Semana 12% · Mês 3%
```

Rótulos (`5h`, `Semana`, `Mês`) em fonte fina; números e `%` em destaque. Se alguma janela atingir o limite, aparece `· limite atingido`. Clicar abre a página de uso do Console.

## Releases (v2.2.0)

Assets prontos em [`releases/`](releases/):

| Asset | Uso |
| --- | --- |
| `opencode-go-usage-plugin-v2.2.0.zip` | plugin do Desktop — descompacte e aponte `plugins` para a pasta |
| `OpenCode-Go-Usage-v2.2.0-macos-arm64.zip` | app nativo — descompacte para `~/Applications` |
| `OpenCode-Go-Usage-v2.2.0-macos-arm64.dmg` | instalador DMG do app (Apple Silicon) |

Histórico completo em [CHANGELOG.md](CHANGELOG.md).

---

## Requisitos (comuns)

- **OpenCode Desktop v2.6.0+** (testado na v2.6.6). O plugin do Desktop exige o servidor local ativo; o app nativo da barra **não** (desde a v2.2.0 ele funciona com o OpenCode fechado — ver §2).
- Login no **OpenCode Console** e assinatura **Go** ativa. O app nativo reutiliza a credencial OAuth que o OpenCode já gravou localmente; ele próprio não faz login nem guarda credencial nova.
- Não funciona na TUI/CLI — são integrações de Desktop/macOS.
- Para o app macOS: macOS 13+ e Command Line Tools (`xcode-select --install`) para compilar.

---

## 1. Plugin no OpenCode Desktop

### Instalar

Adicione o **caminho absoluto da pasta** ao array `plugins` em `~/.config/opencode/opencode.json`:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "plugins": ["/Users/dev/www/opencode-go-usage"]
}
```

O Desktop recarrega automaticamente. Confirme em **Settings → Extensions → Plugins** que **Go Usage Meter** está habilitado e **aprove a permissão `network`** (consultar os limites no servidor local). Se o plugin estiver desativado, use o botão **Reload** nessa mesma tela.

Para desativar sem apagar o caminho do config:

```json
"plugins": ["-go-usage-meter", "/Users/dev/www/opencode-go-usage"]
```

> Se a versão antiga do npm (`opencode-usage-meter`) estiver instalada, remova-a: `opencode plugin remove opencode-usage-meter`. O bundle `.cjs` legado não é mais suportado e as duas versões não devem coexistir.

### Conferir instalação

```sh
opencode plugin list       # deve mostrar: opencode-go-usage  local  /Users/dev/www/opencode-go-usage
```

### Personalizar a aparência

Edite `init.js` — o watcher recarrega o plugin ao salvar:

| Constante | O que controla |
| --- | --- |
| `THIN` | fonte dos rótulos: `{ weight: 200, size: 10 }` (fina e menor) |
| `VALUE` | fonte dos números/%: `{ size: 12 }` (peso normal) |
| `LABEL` | cor/base do texto (`text-muted`, `noWrap`) |
| `ROW` | alinhamento e margens: `justify: "center"`, `px: 6`, `pt: 2`, `pb: 6` |
| `REFRESH_MS` | intervalo de atualização (padrão `30_000`) |
| `TIMEOUT_S` | timeout da requisição (padrão `15`) |

Os textos ficam em `locales/<idioma>.json`. Para adicionar um idioma, crie o arquivo com as mesmas chaves:

`window5h`, `week`, `month`, `limited`, `openConsole`, `loading`, `signedOut`, `noPlan`, `failed`, `stale`.

### Estados exibidos

| Texto | Significado |
| --- | --- |
| `5h … · Semana … · Mês …` | Dados carregados |
| `… · limite atingido` | Alguma janela (5h/semanal/mensal) esgotou |
| `… · desatualizado` | Última consulta falhou; valor anterior mantido |
| `Carregando uso…` | Primeira consulta em andamento |
| `Entre no OpenCode Console para ver o uso` | Sem login no Console |
| `Plano Go não ativo` | Logado, sem assinatura Go no workspace |
| `Uso indisponível` | Falha na consulta e sem valor anterior |

### Problemas comuns

- **Quadrado preto/vazio na barra:** era o bug do botão sem texto no Psychoscript — já corrigido (`ui.button({ text })`, hoje `ui.rich`).
- **Plugin não aparece:** rode `opencode plugin list`, confira o path no config e use **Reload** em Settings → Extensions → Plugins.
- **Sem dados:** verifique login no Console e assinatura Go; o estado exibido indica o motivo.

---

## 2. App nativo na barra de menu do macOS

### Compilar e instalar

```sh
~/www/opencode-go-usage/macos/build.sh
open "$HOME/Applications/OpenCode Go Usage.app"
```

O script compila `macos/main.swift` com `swiftc`, gera `~/Applications/OpenCode Go Usage.app`, marca `LSUIElement` (sem ícone no Dock), aplica assinatura ad-hoc, embute o `.icns` oficial como `CFBundleIconFile` e registra o app como **item de login** — o app aparece com o mesmo ícone do OpenCode no Finder e no Launchpad e sobe automaticamente após cada login.

### Usar

- O ícone na barra é uma **versão em contornos** do logotipo oficial do OpenCode: imagem *template* (preto/transparente, 18×18 pt com @2x de 36 px), que o macOS pinta de branco/cinza conforme o tema. Segue a [HIG da Apple](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar#Menu-bar-extras): barra de 24 pt de altura e imagens template para menu bar extras. No Finder/Launchpad o app mantém o `.icns` oficial colorido. Sem texto, e o realce branco do item é suprimido ao clicar.
- **Clique:** abre o **popover nativo** com **fundo opaco** (sem material glass), cantos arredondados, `5h`, `Semana`, `Mês`, barras de progresso próprias, horários de reset e o botão **Abrir uso no Console**. Abaixo do uso, o mesmo popover mostra o **Top 3 por custo-benefício** (ranking por cota mensal, input, output, cache e capacidade) e a lista de **modelos grátis disponíveis** no Go. Os dados de uso e de modelos são buscados **sem cache a cada abertura** (e a cada 30 s enquanto o painel está aberto).
- **Fechamento:** clicar fora fecha imediatamente (`NSPopover.Behavior.transient`); tirar o mouse fecha após **0,4 s** fora do popover **e** do ícone — movimentos dentro do painel ou a caminho dele cancelam o fechamento. Clicar no ícone novamente também fecha. Se o macOS pedir permissão de **Monitoramento de Entrada/Acessibilidade**, permita para o monitor de movimento do mouse funcionar.
- **Tooltip:** ao passar o mouse, mostra os três percentuais.
- **Encerrar:** `pkill -f OpenCodeGoUsage` (ou encerre pelo Monitor de Atividade).
- Os dois modos (Desktop + barra do macOS) podem rodar simultaneamente — comparam os mesmos limites, sem conflito.

### Funciona com o OpenCode fechado (desde a v2.2.0)

O app da barra **não precisa mais do OpenCode aberto** — e **sem servidor headless e sem processo extra rodando**:

1. Se o servidor local estiver vivo (`service.json` com PID ativo), o app segue usando `GET /api/experimental/usage/limits` dele, como sempre.
2. Se o servidor não estiver no ar (ou a leitura local falhar), o app faz fallback para uma **chamada HTTPS direta e leve**: lê a credencial OAuth do Console já armazenada pelo OpenCode em `~/.local/share/opencode/opencode.db` (tabela `credential`, integração `opencode` ativa — leitura pontual read-only via SQLite, sem escrever nada) e chama `GET https://opencode.ai/zen/go/v1/usage` com `Authorization: Bearer <access>` e o header `x-opencode-org-id: <orgID>` do metadata da credencial. É exatamente o endpoint que o servidor local usa por dentro.

Detalhes:

- O header `User-Agent: opencode/2.6.7` é **obrigatório** na chamada direta: sem um User-Agent reconhecido, a CDN responde `403` (erro 1010).
- Nenhuma API key é lida, pedida ou armazenada; o token é o mesmo da sessão do Console já existente na máquina.
- **Limitação:** se esse token expirar enquanto o OpenCode ficar fechado por um período longo, a leitura direta falha até a próxima abertura do OpenCode (que renova o token no banco automaticamente). Como o app relê o banco a cada consulta (30 s), ele volta a funcionar sozinho assim que o token for renovado — nenhuma ação manual.

### Iniciar automaticamente com o macOS

`macos/build.sh` **já registra o app como item de login** ao compilar/instalar. A operação é idempotente: substitui um item antigo que aponte para outro caminho e nunca duplica o item ao recompilar. O app passa a subir junto com a sessão, sem abrir janela (`LSUIElement`).

Se a instalação veio do zip/DMG (e não do `build.sh`), adicione o app uma vez em **Ajustes do Sistema → Geral → Itens de Login e Extensões** — ou rode o comando abaixo, trocando `$HOME` pelo usuário correto se o app estiver em `/Applications` (pode pedir permissão de Automação):

```sh
osascript -e "tell application \"System Events\" to make new login item at end of login items with properties {path:\"$HOME/Applications/OpenCode Go Usage.app\", hidden:false}"
```

### Configurar / personalizar

Edite `macos/main.swift` e rode `macos/build.sh` novamente:

| Parte do código | O que alterar |
| --- | --- |
| `Timer.scheduledTimer(timeInterval: 30, ...)` | intervalo de atualização |
| `UsageViewController.loadView()` / `update()` | conteúdo e layout do painel (rótulos, barras, fontes e cores) |
| `installMoveMonitor()` / `closePopover()` | fechamento ao clicar fora ou após 0,4 s com o mouse fora |
| `item.button?.image = NSImage(named: "opencode")` | ícone da barra: PNG 16 pt em `macos/assets/`; o `.icns` da mesma pasta é o ícone do app no Finder |
| `setUnavailable()` / `markUnavailable(silent:)` | estado quando nenhuma fonte responde |
| `openConsole()` | URL aberta no clique (padrão: `workspace.usageURL`) |
| `service()` / `serviceAlive(_:)` | de onde ler URL/senha do servidor local e se o PID dele está vivo |
| `consoleCredential()` | lê a credencial OAuth do Console em `~/.local/share/opencode/opencode.db` (read-only) |
| `refreshDirect(silent:)` | fallback leve sem OpenCode: `GET /zen/go/v1/usage` direto, sem subir processo nenhum |

O app lê `~/.local/state/opencode/service.json` (campos `url`, `password` e `pid`) e, com o servidor vivo, consulta `GET /api/experimental/usage/limits` com `Authorization: Basic base64("opencode:<password>")`. Sem servidor vivo, usa a credencial do banco local e chama `https://opencode.ai/zen/go/v1/usage` diretamente (ver seção acima). Nenhuma chave de API é lida ou armazenada pelo app, e nenhum servidor headless é iniciado para isso funcionar.

### Problemas comuns

- **`Go · —` / "servidor indisponível":** desde a v2.2.0 o app funciona com o OpenCode fechado, então isso normalmente significa credencial expirada/ausente (nunca houve login no Console nesta máquina) ou falha de rede na chamada direta — abra o OpenCode uma vez para renovar o token no banco e o indicador volta sozinho, sem reiniciar o app.
- **Item não aparece na barra:** o app não está em execução — rode `open "$HOME/Applications/OpenCode Go Usage.app"`.
- **Depois de editar o código:** recompile com `macos/build.sh` e reinicie o app.

---

## 3. Detalhes técnicos

- Endpoint de uso (servidor local): `GET /api/experimental/usage/limits` — **o mesmo usado pelo comando `/usage`**.
- Endpoint de uso direto (app macOS sem o OpenCode aberto, desde a v2.2.0): `GET https://opencode.ai/zen/go/v1/usage` com `Authorization: Bearer <access>` + `x-opencode-org-id: <orgID>` + `User-Agent: opencode/2.6.7` (sem o User-Agent, a CDN devolve 403/1010). Resposta: `{ "usage": { "rolling"|"weekly"|"monthly": { "status": "ok"|"rate-limited", "percent": N, "resetsAt": "ISO8601" } } }`. O token vem da tabela `credential` de `~/.local/share/opencode/opencode.db` (integração `opencode` ativa; leitura SQLite read-only a cada consulta, então tokens renovados pelo OpenCode são recolhidos automaticamente). Nenhum processo servidor headless é iniciado.
- Catálogo de modelos: `GET https://opencode.ai/inference/go/v1/models` (público, sem API key). Cada item traz `cost.text` (input/output/cache read), `cost.multipliers`, `capabilities` (tools, reasoning/effort, structured output), `limit.context` e `go.monthly_usage` (`go`, `go-plus`, `go-teams`).
- Ranking do Top 3 (somente modelos de chat pagos, com tools e raciocínio): 35% cota mensal + 15% input + 15% output + 15% cache read + 20% capacidade, usando ranks percentuais (empates pela média).
- Modelos grátis: modelos de chat com input/output zerados e sem `go.monthly_usage.go`.
- O app usa `URLSessionConfiguration.ephemeral` (`urlCache = nil`, `reloadIgnoringLocalCacheData`), envia `Cache-Control: no-cache` e adiciona `?_=<timestamp>` na URL de modelos; ao abrir o popover os dados anteriores são descartados e a tela mostra estado de carregamento.
- Atualização: ao abrir o popover e a cada 30 s (com o popover aberto, atualiza uso + modelos; fechado, só o uso/tooltip). Timeout de 15 s para uso e 20 s para modelos.
- Sem API key: autenticação do uso reusa a sessão do Console (plugin e chamada direta do app macOS) ou a senha do `service.json` (servidor local do app macOS).
- Build do app macOS: `macos/build.sh` compila com `swiftc -framework AppKit -lsqlite3` (SQLite só para a leitura pontual read-only da credencial, no fallback sem servidor local).

### Estrutura

```
plugin.toml          manifest Psychoscript (id, contract, capabilities)
init.js              window half: consulta, estado e slot na barra inferior
usage.js             parsing/sumarização da resposta (testável)
locales/             en.json, pt-BR.json, zh-Hans.json
macos/main.swift     app nativo (NSStatusItem) para a barra de menu do macOS
macos/build.sh       compila, instala o .app em ~/Applications e registra o item de login
test/usage.test.js   testes do parser (node --test)
```

### Desenvolvimento

O plugin não tem etapa de build: edite `init.js`/`usage.js` e salve (watcher recarrega). O app macOS precisa ser recompilado após mudanças.

```sh
npm test       # 4 testes do parser
```

---

# English summary

Two ways to show OpenCode Go usage (5h / weekly / monthly) without an API key: a Psychoscript GUI plugin for OpenCode Desktop v2.6.6+ (add the absolute folder path to `plugins` in `~/.config/opencode/opencode.json`, approve the `network` capability in Settings → Extensions → Plugins, edit `init.js`/`locales/` to customize) and a native AppKit menu-bar app (`macos/build.sh`) that shows the official OpenCode icon, opens a solid-background popover with limits, custom progress bars and reset times, a Top 3 value ranking (monthly quota, input/output/cache prices and capability score) and every free Go model, plus an "open Console" button. Usage and model data are fetched without cache on every open (the public `https://opencode.ai/inference/go/v1/models` catalog supplies pricing, capabilities and monthly quotas). The app registers itself as a macOS login item so it starts with every session, reads the local server URL/password from `~/.local/state/opencode/service.json` while OpenCode is open, and — since v2.2.0 — keeps working with OpenCode closed by calling `GET https://opencode.ai/zen/go/v1/usage` directly with the OAuth token already stored in `~/.local/share/opencode/opencode.db` (no headless server, no extra process; if that token expires while OpenCode stays closed, opening OpenCode once renews it and the app picks it up automatically). The plugin queries `/api/experimental/usage/limits` every 30 seconds; both can run together. `npm test` runs the parser tests.

Licença: MIT · Autor do fork: Romeci Santos (`git@romeci.com.br`).
