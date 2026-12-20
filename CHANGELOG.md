# Changelog

## Não publicado

- `macos/build.sh` agora registra o app automaticamente como **item de login** ao instalar/compilar (idempotente, substitui caminho antigo e não duplica o item). O medidor passa a subir junto com a sessão do macOS.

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
