# Changelog

## 2.2.0 — 2026-12-26

### App nativo na barra de menu do macOS

- **Funciona com o OpenCode fechado, sem processo extra**: quando o servidor local não está vivo, o app lê a credencial OAuth do Console já armazenada em `~/.local/share/opencode/opencode.db` (tabela `credential`, integração `opencode` ativa; leitura pontual read-only) e consulta diretamente `GET https://opencode.ai/zen/go/v1/usage` com `Authorization: Bearer` + `x-opencode-org-id` — o mesmo endpoint que o servidor local usa. Nenhum servidor headless é iniciado e nenhum processo fica rodando para isso.
- O header `User-Agent: opencode/2.6.7` é obrigatório na chamada direta: sem ele, a CDN responde 403 (erro 1010).
- Com o servidor local vivo, o caminho continua sendo `GET /api/experimental/usage/limits` dele; se essa leitura falhar, há fallback automático para a chamada direta.
- Limitação conhecida: se o token OAuth expirar com o OpenCode fechado por um período longo, a leitura direta falha até a próxima abertura do OpenCode (que renova o token no banco; o app relê o banco a cada consulta e volta a funcionar sozinho).

### Assets de release

- `releases/opencode-go-usage-plugin-v2.2.0.zip` — plugin para o Desktop (versão alinhada; código do plugin inalterado).
- `releases/OpenCode-Go-Usage-v2.2.0-macos-arm64.zip` — app nativo (Apple Silicon).
- `releases/OpenCode-Go-Usage-v2.2.0-macos-arm64.dmg` — instalador DMG do app.

## 2.1.1 — 2026-12-23

### App nativo na barra de menu do macOS

- Reforça que a lista de modelos é 100% dinâmica: nenhum nome, preço ou cota de modelo existe no código; tudo vem de `GET https://opencode.ai/inference/go/v1/models` a cada abertura.
- Rodapé do popover agora mostra a origem e a hora exata da leitura (`API Go · N modelos lidos · atualizado às HH:MM:SS`), além da contagem total recebida da API.
- Em caso de falha da API a lista é limpa e o estado de erro é exibido; não há fallback nem reaproveitamento de lista antiga (nem em refresh silencioso).

### Assets de release

- `releases/opencode-go-usage-plugin-v2.1.1.zip` — plugin para o Desktop (versão alinhada; código do plugin inalterado).
- `releases/OpenCode-Go-Usage-v2.1.1-macos-arm64.zip` — app nativo (Apple Silicon).
- `releases/OpenCode-Go-Usage-v2.1.1-macos-arm64.dmg` — instalador DMG do app.

## 2.1.0 — 2026-12-23

### App nativo na barra de menu do macOS

- `macos/build.sh` agora registra o app automaticamente como **item de login** ao instalar/compilar (idempotente, substitui caminho antigo e não duplica o item). O medidor passa a subir junto com a sessão do macOS.
- O popover agora busca tudo **sem cache a cada abertura** e mostra, além do uso (5h / Semana / Mês), o **Top 3 por custo-benefício** e todos os **modelos grátis disponíveis** no OpenCode Go.
  - Fonte dos modelos: `GET https://opencode.ai/inference/go/v1/models` (público, sem chave), com `Cache-Control: no-cache` e cache-buster por timestamp.
  - Ranking dos pagos: 35% cota mensal (`go.monthly_usage.go`) + 15% input + 15% output + 15% cache read + 20% capacidade (raciocínio/níveis de esforço, saída estruturada, contexto ≥ 1M, destaque, multimodal). Só entram modelos de chat com ferramentas e raciocínio.
  - Modelos grátis: todos os modelos de chat com custo zero e sem cota mensal; exibem recursos e se treinam com os dados.
  - Enquanto o popover está aberto, o timer de 30 s também atualiza os modelos.

### Assets de release

- `releases/opencode-go-usage-plugin-v2.1.0.zip` — plugin para o Desktop (versão alinhada; código do plugin inalterado).
- `releases/OpenCode-Go-Usage-v2.1.0-macos-arm64.zip` — app nativo (Apple Silicon).
- `releases/OpenCode-Go-Usage-v2.1.0-macos-arm64.dmg` — instalador DMG do app.

## 2.0.0 — 2026-12-20

Primeira versão de release. Dois produtos, com o mesmo backend (endpoint `/api/experimental/usage/limits` do OpenCode, atualizado a cada 30 s):

### Plugin do OpenCode Desktop

- Reescrito para **Psychoscript** (contract 1.22) — não usa mais Electron/SolidJS/Vite.
- Rótulos finos (5h / Semana / Mês) e números em destaque na barra inferior do Desktop.
- Textos em pt-BR, en e zh-Hans; clique abre a página de uso do Console.
- Instalação por path local em `plugins` e permissão `network` aprovada em Settings → Extensions → Plugins.

### App nativo na barra de menu do macOS

- App **AppKit/NSStatusItem** em Swift, ícone oficial do OpenCode em versão template (contornos), tamanho padrão da barra.
- Popover com fundo opaco, percentuais, barras próprias e horários de reset.
- Fecha ao clicar fora ou após 400 ms com o mouse fora do painel e do ícone.
- Ícone do app no Finder/Launchpad via `.icns` oficial embutido.

### Assets de release

- `releases/opencode-go-usage-plugin-v2.0.0.zip` — plugin para o Desktop.
- `releases/OpenCode-Go-Usage-v2.0.0-macos-arm64.zip` — app nativo (Apple Silicon).
- `releases/OpenCode-Go-Usage-v2.0.0-macos-arm64.dmg` — instalador DMG do app.
