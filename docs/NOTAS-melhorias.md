# Melhorias sugeridas na skill `contexto`

Notas de duas sessões reais. A primeira (21/11/2026, projeto `bot-levelingidle2d`)
usou a skill de ponta a ponta: criou-se o contexto, rodou-se `--check` várias
vezes, precisou-se de `--todo` e de `--opencode` no meio da sessão, e o TODO
acabou sendo criado **meses depois** do primeiro bootstrap. A segunda
(01/12/2026, projeto `meketreve-cortes`, OpenCode 2.3.2 no Windows) produziu os
itens 8 e 9: as tools do plugin estão **quebradas** nessa máquina e o `--check`
acusa 8 links podres que existem.

Cada item traz o sintoma observado, o ponto exato no script e uma proposta. Os
itens 1, 2, 5 e 10 são baratos e sem falso positivo; 3, 4, 6 e 9 mexem no `--check`
e pedem teste em alguns projetos antes de virar padrão; 8 é o único que impede
o plugin inteiro de funcionar sob Bun.

---

## 1. `init.sh` diz "created/verified" e esconde o que criou

**Sintoma (21/11).** `init.sh --todo --opencode` **criou `BUGS.md`** e mudou
`tier: 2` → `tier: 3` em `MAP.md`, `STATUS.md` e `LEARNINGS.md`. A saída foi:

```
created/verified in ./.claude/context:
BUGS.md
LEARNINGS.md
...
```

Nada distingue criado de já-existente, e a mudança de tier só apareceu no diff
que o harness injetou depois.

**Onde.**
- `scripts/init.sh:1078` — `say "created/verified in $CTX:"` seguido de `ls "$CTX"`.
- `scripts/init.sh:198` — `copy_missing()` faz `[ -f "$2" ] || cp "$1" "$2"` e não devolve nada.
- `scripts/init.sh:205` — `stamp_frontmatter()` usa `sed` e não compara o valor anterior.

**Proposta.** `copy_missing` ecoa `created: <basename>`; `stamp_frontmatter`
lê a linha `tier:` antes do `sed` e ecoa `tier: 2 → 3` só quando muda. Manter o
`ls` no final como inventário, mas com o "created" antes dele.

**Aceite.** Rodar num projeto tier 2 existente com `--todo`: a saída contém
`created: BUGS.md` e `tier: 2 → 3 (3 arquivos)`; numa segunda execução, nenhuma
das duas linhas aparece.

---

## 2. Backups `*.bak-*` poluem o manifest do MAP

**Sintoma (21/11).** O `--opencode` gerou `opencode.json.bak-20261121-091831`
na raiz; ele entrou no bloco `primeiro nível` de `MAP.md` (que é gerado por
`ls`/`git ls-files`), poluindo o contexto e me obrigando a mover o arquivo
para `/tmp` à mão para limpar o diff.

**Onde.** `scripts/init.sh:139` (`SKIP_DIRS`) exclui **diretórios** apenas;
`:725` (`git ls-files --cached --others --exclude-standard`) não filtra glob de
arquivo.

**Proposta.** Excluir `*.bak*`, `*.orig` e `*~` do manifest e do bundle.

**Aceite.** Criar `x.json.bak-20260101-000000` na raiz e rodar `init.sh`:
o arquivo não aparece no bloco `primeiro nível`.

---

## 3. `--check` não vê "fila em prosa, sem TODO"

**Sintoma (21/11).** `STATUS.md` tinha **5 parágrafos de pendência**
(`Aguardando o jogo`, `Decisão do dono`, `Plano aberto`, `Bloqueios do jogo`,
`Próxima fase`) e o `TODO.md` **nunca existiu** — porque no tier 2 ele é
opt-in. A fila real (ex.: "modularizar e recarregar sem cair") vivia só na
conversa e teria se perdido. Só nasceu quando o dono perguntou.

Detalhe: `--todo --check` **antes** de criar o TODO acusou
`CLAUDE.md is missing the import @.claude/context/TODO.md` — correto, mas
confuso, porque o problema era "não há TODO", não "falta import".

**Proposta (warn-only, sem mudar exit code).**
- existe seção `Pendências|Bloqueios|Próxima fase|Next phase` no STATUS com
  ≥3 itens **e** não há `TODO.md`/`active:false` → `warn: fila em prosa, sem TODO`;
- `TODO active:true` com zero `- [ ]` → `warn: fila vazia, active:false`;
- `TODO active:false` com `- [ ]` → **erro** (item que ninguém vai ler).

**Aceite.** Projeto de teste com STATUS de 3 pendências e sem TODO: `--check`
sai 0 com o warning; com TODO `active:false` e um item, sai 1 com o erro.

---

## 4. `--check` não valida caminhos citados na prosa

**Sintoma (21/11).** `status.md` (raiz, 78 KB, 1.350 linhas) está **parado
desde 14/11** e ainda é chamado de "tracker longo" em `MAP.md:13`,
`MAP.md:55` e `bot/BOT.md:3/14/100`. O check valida ponteiro de `memory/` mas
não caminho citado no MAP/STATUS — então uma fonte morta continua sendo
apontada como viva.

**Proposta.** Extrair `[\w./-]+\.(md|py|sh|json)` das seções manuais:
- não existe → **erro** (link podre);
- existe mas `mtime` > 30 dias **e** a linha contém `fonte|tracker|atual|doc`
  → **warn**.
- whitelist: `http`, `/tmp/`, `~`, `/dev/`, `memory/` (já cobertos por outro check).

**Risco.** Caminho usado como exemplo. Mitigar com a whitelist e warn-only na
primeira versão.

---

## 5. Budget: sugerir o corte, não só acusar o estouro

**Sintoma (21/11).** MAP foi a **60/60** duas vezes e o STATUS a 59/60; a
decisão de o que comprimir foi feita por instinto, editando parágrafo a
parágrafo. O check diz `MAP: 60/60`, não "corte isto".

**Proposta.** Ao estourar, listar as 3 linhas mais antigas por data escrita no
texto (`AAAA-MM-DD` / `DD/MM`) como candidatas, e para `LEARNINGS` sugerir a
tag com mais entradas para promover a `memory/` (regra que já existe no
SKILL.md §5, mas não é aplicada).

**Aceite.** Arquivo de teste com 62 linhas e 3 datas: a saída cita as 3 linhas
mais antigas e o comando de contagem.

---

## 6. Falta `--dry-run`

**Sintoma (21/11).** Para garantir que `init.sh --todo` não mexia no
`opencode.json`, copiei o arquivo para `/tmp` e comparei depois. Metade do
`--check` já faz esse trabalho.

**Proposta.** `--dry-run` que imprime `would create / would update / untouched`
e não escreve. Reaproveitar a lógica do `--check` + a decisão de `copy_missing`.

**Aceite.** `init.sh --dry-run --todo` num projeto sem TODO imprime
`would create TODO.md` e o `ls` final mostra que o arquivo não existe.

---

## 7. Política: quem é o dono de **ativar** o TODO

**Sintoma (21/11).** O SKILL.md §3 diz "`TODO.md`: only when active" — mas
ninguém é dono de decidir ativá-lo. O agente seguiu a política e o TODO só
apareceu quando o usuário perguntou "por que não tem TODO?".

**Proposta.** Uma linha no `SKILL.md` §3 (e no `handoff.md`, se fizer sentido):

> Appeared work of 3+ steps outside the request, or an idea that needs a queue?
> Create/update `TODO.md` and say so in one line. Do not wait to be asked.

**Aceite.** Revisão de texto — nenhum código.

---

## 8. Plugin OpenCode: `process.execPath` roda o próprio `opencode`, não o Node

**Sintoma (01/12, projeto `meketreve-cortes`, OpenCode 2.3.2, Windows).** As tools
`contexto_health`, `contexto_check` e `contexto_status` falham com a **ajuda da CLI do
OpenCode** em vez do relatório:

```text
ERRORS
  Unrecognized flag: --dir in command opencode
  Unrecognized flag: --quiet in command opencode
  Unrecognized flag: --check in command opencode
  Unrecognized flag: --json in command opencode
```

**Onde.** `plugins/opencode/index.ts:95-105` (`makeRunner`). Com o launcher presente:

```ts
const [command, argv] = hasLauncher
  ? [process.execPath, [launcher, script, ...args]]
  : [join(scripts, script), args]
```

O plugin roda **dentro do binário do OpenCode** (Bun embutido), então `process.execPath`
é `...\opencode\bin\opencode.exe`, não `node.exe`. O comando vira
`opencode.exe ctx.mjs init.sh --check --json --dir ...` e a CLI rejeita as flags.

**Reprodução exata (sem o plugin):**

```powershell
& "$env:LOCALAPPDATA\opencode\bin\opencode.exe" "$env:USERPROFILE\.config\opencode\skills\contexto\scripts\win\ctx.mjs" init.sh --check --json --dir "D:\repos\meketreve-cortes"
# -> imprime a ajuda da CLI, com "Unrecognized flag: --dir"
```

**Proposta.** Não confiar em `process.execPath`. Resolver o runtime em ordem:
`process.env.CONTEXTO_NODE` → `node` no PATH (`where.exe node`) → `bun` no PATH →
só então `process.execPath`, e nesse último caso recusar quando o basename for
`opencode`/`opencode.exe` (mensagem: "defina CONTEXTO_NODE"). Alternativa: rodar o
launcher com `cmd /c` quando o PATH tiver `node`, que é o caso desta máquina.

**Aceite.** Num OpenCode 2.3.2 no Windows, `contexto_health` devolve uma linha
`check: ok (N warnings)` ou `check: N problem(s)`, nunca a ajuda da CLI. Teste de
regressão: `process.versions.bun` definido + `process.execPath` terminando em
`opencode.exe` → o runner escolhe `node` do PATH.

---

## 9. `--check` acusa link podre para arquivo que existe em subpasta (falso positivo)

**Sintoma (01/12, `meketreve-cortes`).** `--check` sai `ok (8 warnings)`, mas os 8 são
falsos:

```text
MAP.md cites transcricao.json, which does not exist — stale link?
MAP.md cites plano.json ... STATUS.md cites plano.json ...
MAP.md cites enquadramento.py ... render.py ... textos.py ... textos.md ...
```

Todos existem: `cortes/render.py`, `cortes/enquadramento.py`, `cortes/textos.py`,
`saida/<slug>/plano.json`, `saida/<slug>/transcricao.json`, `saida/<slug>/textos.md`.

A prosa cita o **basename** (é assim que se fala do arquivo no contexto); o check
resolve o caminho relativo a `.claude/context/` e não acha. Resultado: 8 avisos que
treinam o usuário a ignorar o check.

**Proposta.** Antes de acusar, resolver em três passos:

1. relativo à raiz do repo (`git rev-parse --show-toplevel`);
2. relativo ao diretório do arquivo que cita;
3. busca por basename entre os arquivos rastreados (`git ls-files '*/<nome>'`).

Só vira warning se os três falharem. Quando achar em subpasta, opcionalmente sugerir
o caminho completo na mensagem (`render.py -> cortes/render.py`).

**Aceite.** No `meketreve-cortes`, `--check` sai com 0 warnings de link; num projeto
onde o arquivo citado morreu de verdade, continua acusando.

---

## 10. `checked:` duplicado no frontmatter quando o campo não existia

**Sintoma (01/12, `meketreve-cortes`).** Depois do primeiro `--check` que passa, os quatro
arquivos de contexto ficam com **duas** linhas `checked:`:

```yaml
---
updated: 2026-11-30
checked: 2026-12-01
tier: 2
checked: 2026-12-01
---
```

O `git diff` das quatro virou ruído: só a data mudou, mas em duas linhas. O campo em si é
intencional (`init.sh:1349` carimba depois de um check limpo); o bug é duplicar quando ele
**ainda não existe**.

**Onde.** `scripts/init.sh:287-289`:

```sh
if ! grep -q '^checked:' "$f"; then
  sed -e "/^updated: /a checked: $TODAY" -e "/^tier: /a checked: $TODAY" "$f" > "$tmp"
fi
```

As duas expressões `a` disparam quando o arquivo tem `updated:` **e** `tier:` (o caso
normal), então a linha é inserida duas vezes. Reprodução isolada:

```powershell
$t = "$env:TEMP\ctx-fm-test.md"
"---`nupdated: 2026-01-01`ntier: 2`n---`n" | Set-Content -Encoding utf8 $t
& "C:\Program Files\Git\usr\bin\sed.exe" -e "/^updated: /a checked: 2026-12-01" -e "/^tier: /a checked: 2026-12-01" $t
# -> updated, checked, tier, checked  (dois checked)
```

**Proposta.** Escolher **um** âncora:

```sh
if ! grep -q '^checked:' "$f"; then
  if grep -q '^updated: ' "$f"; then a='/^updated: /'
  else a='/^tier: /'
  fi
  sed "${a}a checked: $TODAY" "$f" > "$tmp"
fi
```

**Aceite.** Projeto com `updated:`+`tier:` e sem `checked:`: um `--check` limpo deixa
**uma** linha; um segundo `--check` reescreve a data sem duplicar. Projeto sem `updated:`
recebe a linha depois de `tier:`.

---

## Ordem de execução sugerida

1. **Item 8** (plugin não roda sob Bun — bloqueia `contexto_health`/`check`/`status`; corrigir primeiro).
2. **Item 10** (2 linhas no `stamp_checked`, mata o ruído de diff nos quatro arquivos).
3. **Item 2** (1 regex, zero risco).
4. **Item 7** (texto, zero risco).
5. **Item 1** (10 linhas, testável com `--todo` em projeto tier 2).
6. **Item 6** (`--dry-run`, dá rede de segurança para os seguintes).
7. **Item 9** (resolve o falso positivo dos basenames; o `--check` vira confiável).
8. **Itens 3 e 5** (`--check`, warn-only; rodar em 3-4 projetos antes).
9. **Item 4** (o mais sujeito a falso positivo; deixar por último).

## O que NÃO mexer (funciona bem)

- `--check` não escreve conteúdo (só carimba `checked:` no frontmatter), exit 1 em erro.
- Split script/modelo: o script nunca escreve seção manual.
- `[✗]` vitalício — é o que impede a próxima sessão de repetir o erro.
- `memory/` frio com ponteiros (teto de 15 linhas) e `index.sh` por termo.
- Carriers `--bundle` (AGENTS.md) e `--opencode` (instructions), com backup.

## Reproduzir os sintomas (projeto `bot-levelingidle2d`)

```bash
cd /mnt/HDD1T/repos/bot-levelingidle2d
# 1: criar TODO e ver a saída amalgamada + mudança de tier
/home/meketreve/.config/opencode/skills/contexto/scripts/init.sh --todo
# 2: o backup que entrou no MAP (hoje já foi movido para /tmp)
ls opencode.json*  # antes: opencode.json.bak-20261121-091831
# 4: fonte citada e parada
stat -c '%y %n' status.md
grep -rn "status.md" .claude/context/MAP.md bot/BOT.md
```

---

## 11. Auditoria externa (04/12/2026) — revisão independente, achados verificados no código

Verificado diretamente neste repo (confiança alta, por leitura de código):

- **Exec bit**: `git ls-files -s` mostra `100644` nos 4 scripts (`init.sh`, `index.sh`, `hook.sh`, `install.sh`).
  Consequência: `hook.sh` chama `"$HERE/index.sh"` direto e o recall falha em silêncio em Linux/macOS.
- **Template quebrado**: `templates/LEARNINGS.md`, `STATUS.md`, `BUGS.md` e todos de `templates.en/` têm a linha
  literal `checked: AAAA-MM-DD\n---` (frontmatter não fecha); `templates/MAP.md` está correto. Corrigir os 7.
- **Escrita não-atômica**: `stamp_frontmatter` e `stamp_checked` usam `cat "$tmp" > "$f"` (sem rename).
  Consequência: corrida entre `--check` e append perde escrita; o contrato manda rodar `--check` no fim de
  toda sessão, então N sessões simultâneas rodam exatamente esse caminho.
- **Contradição de doc**: README:119 e SKILL.md dizem que `--check` "writes nothing", mas `stamp_checked`
  reescreve 4–6 arquivos a cada check limpo. Corrigir a doc ou tornar o check sem escrita (preferível).
- **`checked:` duplicado (nota 10)**: `stamp_checked` tem `sed -e "/^updated: /a ..." -e "/^tier: /a ..."` com
  as duas âncoras; frontmatter com `updated:` e `tier:` ganha dois `checked:`.
- **SubagentStop cego**: `hook.sh:81` `[ -f "$mark" ] || exit 0` e o marker só nasce em PreToolUse sobre
  arquivo fora de `.claude/context` — subagente read-only de pesquisa/revisão nunca é lembrado.
- **`--brief` corta em 110 bytes**: `index.sh:163` `cut($5, 110)` — a consequência (fim da linha) cai
  primeiro; o subagente recebe ponteiro, não o fato.

Não verificado ainda (relato de terceiro): perda 59/60 na corrida (prova de existência citada); entrega de
`additionalContext` em SubagentStop; custo em tokens do SKILL.md; dialetos BSD/mawk.

Ordem proposta (consenso da auditoria): (1) exec bit + templates + CI; (2) rename atômico + tirar
`updated:`/`checked:` dos versionados; (3) inbox append-only por escritor + merge; (4) `--brief` completo +
ranking + fold de acentos + staleness; (5+) store por `git-common-dir`, núcleo Node/MCP e SKILL.md enxuto
só se o uso multi-harness justificar.

### Aplicado (04/12/2026) — passos 1 e 2 da ordem acima

- [✓] Exec bit `100755` nos 4 scripts (`git update-index --chmod=+x`); o CI já exigia, o repo não tinha.
- [✓] Os 7 templates com `checked: AAAA-MM-DD\n---` corrigidos (o `templates/MAP.md` PT já estava certo).
  CI novo: frontmatter de todo template fecha na linha 5 + proibição de `\n` literal.
- [✓] `--check` virou read-only de verdade: `stamp_checked` saiu do `check_mode` e agora roda só no path
  normal do `init.sh`. Doc (README/SKILL) passa a ser verdade sem edição.
- [✓] Escrita atômica: `stamp_frontmatter`/`stamp_checked` usam tmp no mesmo diretório + `mv -f`
  (era `cat "$tmp" > "$f"`). Teste de corrida 60 appends × 60 checks: **60/60 appends sobreviveram**
  (era a perda reportada na auditoria). CI também ganhou guard de contagem de `stamp_checked`.
- [✓] `checked:` duplicado: `stamp_checked` reescrito com âncora única (`updated:` como fallback),
  com no-op quando o dia já está carimbado — idempotência conferida por re-run com cksum.
- Verificado por suite local (`.regression-test.sh`, WSL): 10/10 pass. ShellCheck ficou para o CI
  (não instalado no WSL local).
- Skill reinstalada no opencode (`install.sh --only opencode --copy --force`): skill, commands, plugin
  e launcher atualizados; restart do opencode pendente do usuário.
- Pendente da auditoria: inbox append-only (item 3), `--brief` completo (item 4), worktree-store (5),
  Node/MCP (6), SKILL.md enxuto (7).

### Aplicado (04/12/2026, 2ª rodada) — itens 3 e 4 da ordem

- [✓] **Fase 4 — recall/brief** (`scripts/index.sh`): `--brief` com texto completo das top-k entradas
  dentro de orçamento (`--budget N`, default 2400); ranking por score (termos casados + boost `[✗]` +
  match de path) substituindo o AND estrito; fold de acentos PT/EN ("decisao" casa "decisão"); corte
  da listagem 110→160 preservando a cauda; escape de JSON corrigido (era no-op bugado com `\`).
  Testado em gawk e mawk byte a byte; 26/26 + 14/14 (CI steps equivalentes) + 11/11 mawk.
- [✓] **Fase 3 — inbox append-only** (`init.sh --merge`, `index.sh` lendo inbox): escritores fazem
  append em `.claude/context/inbox/<ts>-<writer>.md`; `--merge` valida, deduplica, roteia
  (`memory/<tag>.md` quando pointer existe; `[bug]` → BUGS.md tier 3), inválida vira `! invalid:`
  em `inbox/merged/` (nada é apagado), destino sempre por `>>`. `--check` ignora inbox; segundo
  merge é no-op. Append-only provado por `cmp` de prefixo.
- [✗] **greps com input do usuário** precisam de `-e`/`--`: `grep -qFx "$norm"` com linha que começa
  em `-` era interpretado como flag e falhava exit 2 ("não achou"), comendo dedup em silêncio.
- [✗] **apóstrofo em comentário dentro de string awk** fecha o `'` do programa: comentário novo
  ("the header's verdict") dentro do `awk '...'` do `--brief` quebrou o parse do script inteiro.
  Regra: nenhum `'` em comentário dentro de awk single-quoted; Python conta linhas com quote ímpar.
- [✓] `local ctx="$1" inbox="$ctx/inbox"` numa linha deixa `$ctx` unbound sob `set -u` — expandir
  em linhas separadas.
- [✓] `.githooks/pre-commit` estava `100644` no índice e o próprio hook falhava por isso — `100755`.
- Suite consolidada (fases 2+3+4): 9/9 pass no WSL (corrida 60×60, inbox 30 appends paralelos,
  merge contagem, brief, fold, check read-only). Não verificado localmente: passo `ctx.mjs` do CI
  (node ausente no WSL) e ShellCheck (fica para o CI GitHub).

### Aplicado (04/12/2026, 3ª rodada) — plano "plano-melhorias" P0/P1/P2

Base: `C:\Users\leont\Downloads\skill-contexto-plano-melhorias.md` (análise sobre `b77a722`).

- [✓] **P0.1** basename genérico: `check_prose_paths` (agora `scripts/lib/check.sh`) resolve em 3
  passos (raiz → dir citante → `git ls-files`/find com prune); genéricos (`index.*`, `README.*`,
  `package.json`...) são pulados; staleness mantida só para caminhos resolvidos literalmente.
  Falso positivo do tipo `cortes/render.py` citado como `render.py` não existe mais.
- [✓] **P0.3** SubagentStop: lembrete dispara SEMPRE (sem depender do marker do PreToolUse);
  once-only via `.reminded`. Assertion do CI invertida (`a3` agora espera o lembrete).
- [✓] **P0.4** `scripts/contexto` oficializado: `promote` real (learnings/memory/bugs com fallback
  tier<3, verdict validado), `SKILL_DIR` resolve os locais de instalação (`~/.config/opencode/skills/
  contexto` etc.), launcher só com node presente. 12/12 no WSL.
- [✓] **P0.5** plugin: `runner.ts` (`pickRunner` pura), `package.json`/`tsconfig.json`/`types.d.ts`
  (declaração ambient do `@opencode/plugin`), `runner.test.mjs` 7/7, CI com node 22 (strip-types).
  `tsc --noEmit` não rodado localmente — fica para o CI; se falhar, ajustar `types.d.ts`.
- [✓] **P1.1** testes fora do YAML: `tests/smoke.sh` com 20 grupos selecionáveis (runner com
  `--list`), nada perdido do YAML antigo; job `macos-latest` adicionado; `tests/budgets.sh` novo.
  Aviso: helpers BSD/macos verificados por raciocínio, o job macos é o primeiro teste real.
- [✓] **P1.2** split: `scripts/lib/check.sh` (26,5 KB) + `scripts/lib/opencode.sh` (6,8 KB),
  source incondicional; init.sh 74,7 KB → 43 KB. Sem dependência circular real; `check_format`
  movida apesar do uso no path normal (source resolve).
- [✓] **P1.3** budgets: `tests/budgets.sh` sincroniza init.sh+lib/check.sh, plugin BUDGET,
  SKILL.md §5 e reference/budgets.md; falha ruidosa se qualquer formato mudar.
  (Consertado pelo pai após o split: grep tem de incluir `scripts/lib/check.sh`.)
- [✓] **P1.5** `updated:` só re-carimba quando o corpo manual muda (cksum fora de frontmatter e
  auto-blocks; estado em `${TMPDIR}/contexto-updated-hash-<projeto>`); `checked:` segue diário.
- [✓] **P2.1** tier: `pnpm-workspace.yaml`, `nx.json`, `turbo.json`, `[tool.uv.workspace]` → tier 3;
  pyproject normal → 2. Bônus: `--migrate` não duplica mais `## Comandos`.
- [✓] **P2.2** raiz limpa: `handoff.md` → `docs/handoff-2026-11-17.md` (arquivado com nota),
  `NOTAS-melhorias.md` → `docs/`. Zero referências quebradas.
- [✓] **P2.4** README documenta python3 para `--opencode` e o fallback `--bundle`.
- [✗] **find sem prune** no passo 3 do basename devolve `.` e resolve qualquer nome — podar
  `-name .git -prune`/`-type f` ANTES do `-print`.
- [✗] **greps com input** precisam `-e`/`--` e **apóstrofo em comentário dentro de `awk '...'`**
  fecha o string — reler as lições da 2ª rodada (P1.4); ambas re-mordem quem esquece.
- [✗] **colisão de lote paralelo**: o teste de budgets grepa `scripts/init.sh` e o split moveu os
  cases para `lib/` — teste quebrou ruidosamente (correto, era o objetivo) e foi consertado para
  incluir os libs. Lição: teste de sincronia precisa seguir a estrutura do código que inspeciona.
- [✗] **SC2034 pré-existente** (`carrier_ok`, depois da split em `lib/check.sh:468`): variável morta
  removida; `MIGRATE`/`WANT_OPENCODE` são falsos positivos (consumidos pelos libs) — diretiva com
  comentário em vez de "correção".
- [✗] **estado do hash por basename** pode colidir entre projetos homônimos em paths diferentes —
  aceito: só re-carimba uma vez a mais, mesmo nível de robustez do resto do scaffold.
- Suite final: **21 PASS / 0 FAIL** no WSL (SKIPs: node, npm, shellcheck — CI roda de verdade).
- Pendente do plano: **P2.3** (SKILL.md enxuto) e **tag `v1.5.0`** (feita nesta rodada pelo pai,
  após commit) — `handoff.md` e `NOTAS-melhorias.md` movidos para `docs/`.

### Aplicado (04/12/2026, 4ª rodada) — fails do plugin + tag v1.6.0

Verificação externa (relato com node 24 no host) pegou 2 fails que a suite local do WSL não vê
(WSL sem node → SKIP mascarava o `plugin_typecheck`):

- [✗] **`tsc --noEmit` quebrava** (`TS2307 @opencode/plugin`, `TS5097 import .ts`, cascata `TS7006`):
  `tsconfig.json` tinha `"include": ["index.ts", "runner.ts"]` — o `types.d.ts` não entrava no build,
  então a declaração ambiente era ignorada; e faltava `allowImportingTsExtensions` para o import
  `"./runner.ts"`. Correção: incluir `types.d.ts` + ligar a flag. `tsc --noEmit` → rc 0.
- [✗] **runner.test.mjs 6/7** (teste (a2) win32 esperava `C:\tools\node.exe`, obtido `undefined`):
  `buildPath` no ramo win32 usava o `join` real do `node:path` — no POSIX produz `C:\tools/node.exe`,
  que nunca casa com o `exists()` fake. Correção: join manual com `\` (trailing separator limpo),
  `join` removido do import. `node --test` → **7/7**.
- Lição: **SKIP local mascara fail real** — um teste que exige node num ambiente sem node precisa de
  pelo menos um runner com node antes do merge (host Windows ou CI). A suite do WSL dizia 21/0
  porque `plugin_typecheck` pulava.
- Tag **`v1.6.0`** criada após a correção (a v1.5.0 pinava a versão antiga do SKILL.md).

### Aplicado (04/12/2026, 5ª rodada) — consertos, `--gc`, filtros do index, teste da cópia instalada

Aplicado o plano `skill-contexto-plano-melhorias (2).md`. Itens grandes de layout (sharding, worktree-store,
`--import`, `onboard`, `doctor`) ficam para sessão própria; aqui só o que era cirúrgico.

**Consertos rápidos (pai):**
- `.gitignore`: `node_modules/` (o `npm install` do teste do plugin deixava lixo rastreável).
- `init.sh`: chave do scratchpad de `updated:` passou de basename para `cksum` do `$DIR` completo — dois
  projetos homônimos em pais diferentes não colidem mais (4 projetos → 4 chaves distintas, verificado).
- `contexto promote --dir DIR`: promove de fora do projeto sem depender de `cd`; verificado que roteia
  para o projeto certo e não vaza para outro.

**`init.sh --gc` (subagente, arquivos `scripts/init.sh` + `scripts/contexto`):** modo autônomo, exclusivo
com `--check`/`--status`/`--merge` (`--gc --dry-run` é o único dry-run permitido). Operações verbatim:
dedup de linhas de entrada idênticas → promove a tag mais cheia (>8) para `memory/<tag>.md` + pointer →
arquiva `[↻]` com mais de 180 dias. Nunca toca `[✓]`/`[✗]`. Backup `LEARNINGS.md.bak-gc`, escrita atômica
(tmp+mv), append em `memory/`. `contexto gc` é passthrough. Idempotente (`nothing to do` na 2ª execução).

**`index.sh` filtros + `--stats` (subagente):** `--tag` (match exato com fold de acento/case), `--since
YYYY-MM-DD` (comparação lexicográfica), `--file PATTERN` (glob no texto), combináveis entre si e com TERM,
`-x`, `--brief`, `--json`, `-n`; filtros aplicados **antes** do score e do corte. `--stats` = relatório
global (arquivos/entradas por tipo, vereditos, top tags, 3 mais antigos, budget); com `--json` vira um
objeto único validado por `python3 json.load`. Flags sem argumento/data inválida → usage + exit 1.

**`test_installed_copy` (subagente):** instala num `HOME` descartável (`--only agents --copy`), roda
scaffold + `--check` + `contexto version`/`index` **a partir da cópia** — prova que o `source scripts/lib/*.sh`
relativo a `BASH_SOURCE` funciona numa instalação parcial. Fecha a ressalva do P1.2.

**Bug real encontrado ao integrar (pai):**
- [✗] **`stamp_manual` deixava `updated: YYYY-MM-DD` num re-scaffold.** O atalho "mesmo hash do corpo
  manual + mesmo tier → mantém os stamps" hasheia só o corpo (frontmatter fora), e o corpo do template é
  idêntico ao de um arquivo já carimbado. Se `.claude/context/` é apagado e o `init.sh` roda de novo no
  mesmo path, o scratchpad velho casa o hash e o stamp é pulado → placeholder → `--check` falha. Só
  aparecia na 2ª execução do mesmo path (por isso passou no primeiro teste). Correção: o atalho não vale
  quando o arquivo ainda tem `updated: YYYY-MM-DD`. Reproduzido (scaffold → `rm -rf .claude` → scaffold →
  `--check`) e verificado rc 0.
- Lição: **estado em scratchpad fora do repo + arquivo recriado do template = falso "nada mudou".** Qualquer
  otimização por hash precisa incluir o campo que ela decide não reescrever (aqui, o próprio `updated:`).

**Lições de implementação (subagentes):**
- [✗] dedup de linhas idênticas tem de ser restrito a linhas de **entrada** — aplicado ao arquivo inteiro,
  colapsa os `---` do frontmatter e do auto block.
- [✗] extração de tag tem de pular o prefixo `[YYYY-MM-DD]` — o primeiro `[...]` é a data, não a tag.
- [✗→✓] **`contexto` resolvia `SKILL_DIR` errado** quando rodado como `<skill>/scripts/contexto`: usava o
  próprio diretório (`.../scripts`) como raiz da skill e procurava `.../scripts/scripts/init.sh`; `version`
  devolvia `unknown`. Só funcionava em `~/.local/bin` (sem `init.sh`/`SKILL.md` → caía nos candidatos) ou com
  `CONTEXTO_SKILL_DIR`. Correção: se o diretório tem `init.sh` mas não `SKILL.md`, sobe um nível. O
  `test_installed_copy` mascarava o bug porque `test -n "$v" && test "$v" != unknown` não dispara `set -e`
  quando a última comparação falha — separado em dois `test` e agora compara com o `version:` do SKILL.md copiado.

**Testes:** `test_gc` e `test_index_filters` (assertions dos subagentes) foram ligados ao `tests/smoke.sh`;
`install_matrix` ganhou `mkdir -p /tmp/smoke-proj` (não depende mais de `smoke_tiers` ter rodado). Suite
final: **23 grupos, 0 FAIL** no WSL (SKIPs legítimos de node/npm/shellcheck); plugin no host Windows:
`tsc --noEmit` rc 0 e `node --test` **7/7**.

**Docs:** `SKILL.md` §1 ganhou `--gc`, §3 ganhou `--tag/--since/--file/--stats`, versão → **1.7.0**;
`README.md` (comandos, layout, bullets) e `reference/budgets.md` (o `--gc` automatiza a metade mecânica do
over-budget) atualizados.
