<div align="center">
  <img src="assets/logo.svg" width="240" alt="love">
  <p>Você decide. O Claude faz o trabalho.</p>
  <p><a href="README.md">English</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="CONTRIBUTING.md">Como contribuir</a></p>
  <p>
    <a href="https://github.com/thdtr/love/actions/workflows/ci.yml"><img src="https://github.com/thdtr/love/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
    <a href="https://github.com/thdtr/love/releases/latest"><img src="https://img.shields.io/github/v/release/thdtr/love" alt="Release"></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="Licença"></a>
  </p>
</div>

O love é um plugin do [Claude Code](https://code.claude.com/docs/pt/overview) para desenvolver software com agentes. Você aprova uma spec curta, o Claude implementa em passos pequenos, com teste, e abre o pull request. As verificações rodam a cada edição e a cada commit, e o que está pronto pode ir para bots.

## O que você precisa

- Linux
- Claude Code
- git, bash 5 e jq
- [GitHub CLI](https://cli.github.com/), logado com `gh auth login`
- [gitleaks](https://github.com/gitleaks/gitleaks), se quiser barrar senhas e chaves antes de cada commit
- [Podman](https://podman.io/), só para bots

## Instalação

```sh
claude plugin marketplace add thdtr/love
claude plugin install love@love
```

Abra o Claude Code no seu projeto e rode `/kickoff`. Ele pergunta só o que o código não responde e mostra cada mudança antes de escrever. Num projeto que já usa o love, ele só configura a sua máquina.

## Comandos

| Comando | O que faz |
|---|---|
| `/kickoff` | Configura o projeto, ou só a sua máquina quando o projeto já está configurado |
| `/spec` | Sozinho, mostra sua caixa de entrada. Com uma descrição ou `#42`, faz a entrevista e escreve a spec |
| `/build` | Implementa a spec fatia por fatia, cada uma com teste e commit, e revisa no final |
| `/fix` | Acha a causa do bug antes de mexer no código. Também serve para mudanças pequenas |
| `/wrap` | Abre o pull request e espera o CI. Só faz o merge quando você mandar |
| `/bot` | Manda issues prontas para os bots |

## Uma feature do começo ao fim

```text
> /spec "o cliente pode salvar produtos numa lista de desejos"
> /clear
> /build wishlist
> /clear
> /wrap
```

- O `/spec` pergunta só o que importa, cada pergunta com uma resposta sugerida, e escreve `docs/specs/wishlist.md` num branch novo.
- O `/build` dá a cada fatia um teste que falha primeiro, o código e um commit. Ele pergunta antes quando envolve dados, permissões ou dinheiro. No final, dois revisores que não viram a conversa passam pelo diff, um comparando com a spec e outro procurando bugs.
- O `/wrap` abre o pull request com as decisões que o Claude tomou sozinho, os pontos que merecem sua atenção e a prova de que funciona. O merge é seu.

Para um bug, rode `/fix "o total do carrinho ignora o cupom"`.

## Caixa de entrada e quadro

O `/spec` sozinho lista o que está esperando por você, ou seja, perguntas dos bots, pull requests prontos para o merge e CI quebrado.

As issues do GitHub são o quadro, e uma label mostra onde cada card está.

```text
needs-decision  →  ready  →  building  →  review
     você          você      Claude       você
```

## Bots

O bot implementa uma issue `ready` dentro de um container do Podman que só acessa o GitHub, a Anthropic e os registros de pacotes do projeto, e abre o pull request. Quando precisa de uma decisão, pergunta na issue. Bot nunca faz merge.

A configuração é feita uma vez por máquina.

1. Rode `/kickoff` e diga que vai usar bots.
2. Rode `claude setup-token` e copie o token.
3. Crie um [token fine-grained do GitHub](https://github.com/settings/personal-access-tokens/new) só para este repositório, com leitura e escrita em contents, issues e pull requests.
4. Salve os dois tokens.

```sh
mkdir -p ~/.config/love
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\nGH_TOKEN=%s\n' 'token-do-claude' 'token-do-github' > ~/.config/love/bot.env
chmod 600 ~/.config/love/bot.env
```

`/bot` manda a issue pronta mais antiga e `/bot 3` manda até três. No máximo três rodam ao mesmo tempo. Os logs ficam em `.love/bot/logs/<issue>.log`.

## O que roda sozinho

| Quando | O que acontece |
|---|---|
| Depois de cada edição | O arquivo é formatado |
| Antes de cada commit | Rodam tipos, lint e os testes do que mudou, o gitleaks procura segredos, código não entra direto na main, uma spec precisa ter suas seções e um comando Verify por fatia, e um teste C# que já existe não pode ser removido, pulado ou alterado sem uma linha `Test-change:` |
| No fim de cada resposta | A mesma verificação roda no que ficou sem commit |
| Antes do merge | O merge espera o CI passar |

Uma verificação que falha barra o commit, e o Claude corrige a causa. As verificações de commit são git hooks em `.githooks/` do projeto, então também rodam a partir de um terminal ou de outro agente, e `--no-verify` é recusado. As verificações em si ficam no `scripts/gate.sh`, e o CI roda o mesmo script com `--all`.

## O que ele adiciona ao projeto

| Caminho | Para que serve |
|---|---|
| `AGENTS.md` e `CLAUDE.md` | Como trabalhar neste projeto, em menos de 6 KB |
| `docs/PROJECT.md` | Produto, regras de negócio e arquitetura, em menos de 16 KB |
| `docs/specs/` | As specs em andamento. O `/wrap` passa cada uma para o `PROJECT.md` |
| `REVIEW.md` | O que o `/code-review` confere além de bugs |
| `scripts/gate.sh` e `scripts/format.sh` | As verificações e os formatadores |
| `.githooks/` | As verificações de commit, ligadas em cada clone com `git config core.hooksPath .githooks` |
| `.claude/` | Permissões, configuração do plugin e regras para testes e interface |
| `.github/workflows/ci.yml` | O CI |
| `.love/bot/` | O container dos bots, se você usar |

## Segurança

O Claude não consegue ler suas chaves SSH, credenciais de nuvem nem o token do gh, e force push é bloqueado. Push, merge e issue nova pedem sua confirmação. Deixe só credenciais de desenvolvimento no `.env`.

## Atualização

Projetos configurados pelo `/kickoff` atualizam o love sozinhos. Na mão, abra `/plugin`, depois Marketplaces, `love` e Update. As mudanças estão no [changelog](CHANGELOG.md).

## Como contribuir

Veja o [CONTRIBUTING.md](CONTRIBUTING.md) e o [SECURITY.md](SECURITY.md).

## Licença

[MIT](LICENSE)
