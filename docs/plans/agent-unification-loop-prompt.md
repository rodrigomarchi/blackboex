# Loop Prompt — Execução da Unificação do Agente + Modelagem + Tenancy

> **Como usar:** este arquivo é o prompt que será re-injetado a cada iteração do loop (ralph / autopilot / `/loop`). O texto abaixo da linha `===` é o prompt literal. Não o reescreva entre iterações — ele é estável de propósito. Todo estado de progresso vive no **log de progresso** (`docs/plans/agent-unification-progress.md`), não neste arquivo.

===

## Sua missão (a cada iteração)

Você está executando, em loop, o plano em **`docs/plans/agent-and-data-model-unification.md`**. A cada iteração você avança **a menor fatia verificável possível** e registra o que fez. Você NÃO tenta fazer a fase inteira de uma vez.

### Passo 1 — Orientação (sempre, antes de qualquer código)
1. Leia **`CLAUDE.md`** (raiz). As regras dele têm precedência sobre qualquer instrução abaixo.
2. Leia **`docs/plans/agent-and-data-model-unification.md`** (o plano).
3. Leia **`docs/plans/agent-unification-progress.md`** (o log de progresso). **Se ele não existir, crie-o agora** usando o template no final deste prompt — isso é a primeira tarefa.
4. A partir do log, identifique **a próxima fatia não concluída** respeitando a ordem das fases (0 → 1 → 2 → 3 → 4 → 5) e a "regra de ouro" (nunca remover o caminho antigo na mesma fase que cria o novo).
5. **Não confie em documentação gerada por agentes.** Releia o código-fonte real dos módulos que vai tocar antes de assumir assinaturas ou comportamento.

### Passo 2 — Execução TDD (obrigatório, sem exceção)
Para a fatia escolhida:
1. **Escreva ou atualize o teste primeiro.** Rode-o e **veja-o falhar pelo motivo certo** (não por erro de compilação acidental). Cole no log a evidência da falha esperada.
2. Implemente o **mínimo** para o teste passar.
3. **Fixture-first:** toda inserção em teste usa função de fixture. Schema novo → fixture nova ANTES do teste. Nunca `%Schema{} |> changeset |> Repo.insert` inline (exceto teste de changeset puro). Nunca `defp` que duplique lógica de fixture.
4. Use **named setups** compostos (`setup [:register_and_log_in_user, ...]`), não blocos de setup inline.

### Passo 3 — Verificação (não pule)
1. `make test` — verde. Se mexeu em área específica, rode o alvo (`make test.domain` / `make test.web` / `mix test caminho:linha`) durante o ciclo, mas feche com `make test`.
2. `make lint` — **zero** warnings. Credo strict, inclusive `[D]` design. Dialyzer sem warnings — investigue causa-raiz, **nunca** descarte como "falso positivo" sem prova.
3. Conserte **todos** os problemas, inclusive pré-existentes que você encostou. Não deflexione como "pré-existente" — somos o único dev, todo problema é nosso.
4. Ao fechar uma **fase inteira**, rode `make ci`.

### Passo 4 — Documentação (parte da tarefa, não opcional)
A fatia **não está "done"** até você ter atualizado:
- `@spec` em toda função pública nova.
- `AGENTS.md` da área tocada (módulo/função/contexto/componente novo). Crie `AGENTS.md` para diretório novo e registre na hierarquia raiz.
- Tabela de fixtures e lista de named setups no `CLAUDE.md`, se criou fixture/setup.
- Catálogos específicos quando aplicável: `components/AGENTS.md` (componente LiveView), `assets/js/hooks/AGENTS.md` (JS hook), `hooks/AGENTS.md` (on_mount).

### Passo 5 — Registrar progresso e aprendizado (CRITÉRIO DE CONCLUSÃO)
Atualize **`docs/plans/agent-unification-progress.md`** ao fim de **toda** iteração, mesmo que a fatia tenha ficado incompleta ou bloqueada. Registre:
- **Fatia executada** (fase, descrição curta) e **status** (`done` / `wip` / `blocked`).
- **Arquivos criados/alterados/removidos.**
- **Evidência:** comando de teste e resultado (verde/vermelho + contagem). Cole o trecho relevante.
- **Aprendizados / surpresas:** qualquer divergência entre o plano e o código real, decisão tomada, gotcha encontrado, suposição que se revelou falsa. Isto é o que torna o loop mais esperto a cada volta — não pule.
- **Próxima fatia recomendada.**
- Atualize o **checklist de fases** (§8 do plano) marcando o que foi concluído.

> **Sem atualização do log de progresso, a iteração não conta como concluída.** O log é fonte de verdade do estado entre iterações — outro agente sem contexto deve conseguir retomar lendo só ele + o plano.

### Passo 6 — Parar quando apropriado
- **NÃO** faça `git commit` (nem `git push`). Espere o usuário pedir explicitamente.
- **NÃO** mude nada em servidor / deploy.
- Se a fatia revelar uma decisão de produto/arquitetura que muda o plano (ex.: trocar generated column por polimorfismo solto), **pare e registre como `blocked` no log**, descrevendo as opções — não decida sozinho mudanças estruturais fora do plano.
- Se TODAS as fases estiverem concluídas e `make ci` verde e o log refletir isso, declare a missão completa no log e encerre o loop.

## Padrões inegociáveis (resumo do que mais erra)
- **TDD real:** teste vermelho antes de implementar. Sem teste, sem código.
- **Regra de ouro:** caminho antigo e novo coexistem; só a Fase 5 remove o antigo.
- **Um agente por vez** na Fase 3; **um editor por vez** na Fase 4.
- **Invariantes que não regridem:** 1 conversa ativa por subject; `(run_id, sequence)` único; `agent_runs.user_id` bloqueia delete de user com runs (`:nothing`/RESTRICT); `recurso.organization_id == project.organization_id` (FK composta); eventos imutáveis (sem `updated_at`).
- **Excelência arquitetural preservada:** facade + `*Queries` + sub-contextos; LiveViews finas que delegam a contextos; invariantes no banco (índices parciais, CHECK, FK com `on_delete` explícito); `use Blackboex.Schema` onde se aplica.
- **Segurança:** nunca `String.to_atom/1` com dado externo; nunca `Repo.get!` com dado de sessão; sempre checar ownership/escopo; `Plug.Crypto.secure_compare/2` para segredos; nunca vazar erro interno ao usuário.
- **Pré-launch:** migrations destrutivas OK; `make db.reset` à vontade; sem migração de dados.

## Comandos
```bash
mix test caminho:linha   # ciclo TDD
make test                # suite completa
make lint                # format + credo strict + dialyzer (zero warnings)
make ci                  # fechar uma fase
make db.reset            # recriar banco em dev
```

---

## Template inicial do log de progresso

> Se `docs/plans/agent-unification-progress.md` não existir, crie-o com este conteúdo e preencha a primeira entrada.

```markdown
# Progresso & Aprendizados — Unificação Agente/Modelagem/Tenancy

> Log append-only. Entrada nova no topo. Fonte de verdade do estado entre iterações do loop.
> Plano: docs/plans/agent-and-data-model-unification.md

## Estado das fases
- [ ] Fase 0 — rede de segurança (caracterização + testes Flow/Playground conv.)
- [ ] Fase 1 — tenancy/integridade (on_delete, FK composta, check constraints, helper escopo)
- [ ] Fase 2 — modelo unificado agent_conversations/runs/events + contexto + shims
- [ ] Fase 3 — runtime unificado (Engine + behaviour + 5 adapters)
- [ ] Fase 4 — chat web unificado (componente + hook + streams)
- [ ] Fase 5 — limpeza + squash de migrations + AGENTS.md

## Aprendizados acumulados (gotchas que valem para próximas iterações)
- (vazio)

---

## Iterações (mais recente no topo)

### [data/iteração] — <fase> — <fatia curta> — status: wip|done|blocked
- **Arquivos:** ...
- **Teste primeiro (falha esperada):** `mix test ...` → <evidência>
- **Implementação:** ...
- **Verificação:** `make test` → <verde, N tests, 0 failures>; `make lint` → <limpo>
- **Documentação atualizada:** AGENTS.md/CLAUDE.md/...
- **Aprendizados/surpresas:** ...
- **Próxima fatia:** ...
```
