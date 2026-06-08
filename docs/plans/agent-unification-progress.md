# Progresso & Aprendizados — Unificação Agente/Modelagem/Tenancy

> Log append-only. Entrada nova no topo. Fonte de verdade do estado entre iterações do loop.
> Plano: docs/plans/agent-and-data-model-unification.md

## Estado das fases
- [x] Fase 0 — rede de segurança (caracterização + testes Flow/Playground conv.)
- [x] Fase 1 — tenancy/integridade (on_delete, FK composta, check constraints, helper escopo)
- [x] Fase 2 — modelo unificado agent_conversations/runs/events + contexto + fixtures
      (passo 5 "shims" REVOGADO pela decisão disruptiva — cutover por-família na Fase 3+)
- [x] Fases 3+4+5 (fundidas, por-família, disruptivas — sem shims, sem código morto)
  - [x] Fundação `Agents.*` runtime (Engine/Adapter/Session/ChainRunner/KickoffWorker/StreamManager/Topics)
  - [x] Playground — adapter + entrypoint + web + DELETE antigo + drop tabelas
  - [x] Page — adapter + entrypoint + web + DELETE antigo + drop tabelas
  - [x] Flow — adapter + entrypoint + web + DELETE antigo + drop tabelas
  - [x] API — adapter (fat) + entrypoint + web + admin + DELETE antigo + drop tabelas
  - [x] Project (meta-orquestrador) — cutover do MODELO de conversa p/ AgentConversations
        (subject :project); runtime do orquestrador permanece (planner síncrono +
        :project_orchestration + tópicos project_plan:); DELETE ProjectConversations +
        drop tabelas project_*; FK plans.run_id → agent_runs; seam normalize removido
  - **TODAS as 5 famílias unificadas. Back-end 100% no `Blackboex.AgentConversations`
    + `Blackboex.Agents`. Zero contextos `*Conversations` antigos, zero runtimes
    duplicados, zero tabelas de conversa antigas.**
- [~] Final (limpeza):
  - [x] Filas/sups Oban órfãos — varridos: NENHUM (as 4 filas `analytics`/`flows`/
        `agents`/`project_orchestration` têm workers; só `Agents.SessionRegistry`/
        `SessionSupervisor` no supervision tree). Sem refs de CÓDIGO a módulos
        deletados (só notas históricas "is gone" em docs).
  - [x] AGENTS.md global / hierarquia CLAUDE.md — corrigidos (removida entrada órfã
        `flow_conversations/AGENTS.md`, repontados comentários stale).
  - [ ] Squash de migrations (87 arquivos) — **operação de DEPLOY, não código
        seguro-autônomo. Confirmado tecnicamente, não faço unilateralmente porque
        QUEBRARIA a migração de produção.** Evidência:
        - `Blackboex.Release.migrate` = `Ecto.Migrator.run(repo, :up, all: true)` —
          roda os MÓDULOS de migration COMPILADOS no release. Releases de produção
          NÃO têm `mix`/`structure.sql`. Logo a abordagem limpa (structure.sql +
          `ecto.load`) é INCOMPATÍVEL com este deploy.
        - Um squash via migration-baseline única (deletar as 87 + 1 nova que recria
          o schema) funciona em release, MAS os servidores sun/moon já têm as 87
          versões no `schema_migrations`; no próximo deploy o `Release.migrate`
          tentaria rodar a baseline (versão nova) → `CREATE TABLE` em tabelas
          existentes → FALHA. Só funciona se os DBs dos servidores forem RESETADOS
          (drop+recreate) — operação destrutiva via Ansible/DeployEx, território do
          usuário (e o sistema NUNCA muda servidores fora do Ansible).
        - **Procedimento p/ o usuário executar (pré-launch, sem dados):** (1) gerar
          1 migration baseline que recria o schema atual (de `pg_dump --schema-only`
          do DB já migrado, via `execute/1`, ou um novo `mix ecto.gen.migration` +
          DDL); (2) deletar as 87 antigas; (3) `make db.reset` local p/ validar que
          a baseline reproduz o schema + `make test` verde; (4) no deploy: dropar o
          DB de cada servidor e deixar o `Release.migrate` reconstruir da baseline
          (ou `bin/blackboex eval "Blackboex.Release.<reset>"`). Custo/benefício:
          puramente cosmético (menos arquivos); risco de drift se a baseline não
          reproduzir 1:1 (generated columns/CHECKs/índices parciais/FK compostas).
          **Recomendação: adiar até o lançamento ou fazer junto de uma janela de
          deploy dedicada.** As 87 migrations atuais aplicam limpo (suite verde).
- [x] Fase 4 (consolidação do chat web) — `Editor.AgentChat` (`agent_chat/1`)
      parameterizado por `variant` consolida os 3 painéis de chat-streaming
      idênticos (Flow/Page/Playground) sobre o shell compartilhado
      `chat/panel.ex`. API (`ChatPanel`, LiveComponent stateful c/ review de
      edit-proposal + steps de pipeline) e Project (`ProjectAgentChatPanel`,
      renderiza plan-cards/entries de domínio) MANTIDOS por design — superfícies
      genuinamente divergentes, ambas já compondo o mesmo shell canônico. Forçá-las
      no componente único regrediria fluxos sem ganho real de DRY. Painéis
      `flow/page/playground_chat_panel` deletados. make test/lint verdes.

## Aprendizados acumulados (gotchas que valem para próximas iterações)
- **O baseline do plano está DESATUALIZADO.** O plano (Fase 0) afirma que
  `flow_conversations`/`playground_conversations` têm "zero testes". FALSO: ambos
  já têm testes de facade abrangentes (`flow_conversations_test.exs` 577 linhas,
  `playground_conversations_test.exs` 488 linhas) cobrindo get_or_create/archive,
  create_run, append_event (unicidade `(run_id, sequence)`), complete/fail/cancel,
  list_runs/list_events, thread_history e increment_conversation_stats. As 5
  fixtures de conversa também já existem. Provável resultado do plano paralelo
  `ai-agent-editing-*`. **Reavalie sempre o estado real antes de assumir o plano.**
- **Caracterização ≠ TDD red-first.** Testes de caracterização travam comportamento
  EXISTENTE → passam de primeira (esse é o objetivo). O "veja falhar primeiro" do
  CLAUDE.md vale para features novas. Para caracterização, a validação de que o
  teste é significativo vem de ele exercitar o pipeline real (kickoff→session→
  chain→apply) e depender do stub do LLM — não de um vermelho artificial.
- **Stub do LLM tem 2 formatos no repo, ambos válidos.** O `DefinitionPipeline.call_llm`
  faz `rescue → fallback para generate_text`. Logo: o caminho do Flow tolera tanto
  `ClientMock.stream_text → {:ok, %ReqLLM.StreamResponse{}}` (ver `definition_pipeline_test`)
  quanto `{:ok, Stream...}` (ver `session_test`); o que importa é `generate_text`
  devolver `{:ok, %{content: <fenced json>, usage: ...}}`. Usei o `StreamResponse`
  por ser o contrato fiel do path do Flow.
- **`@minimal_flow` é uma definition que passa `BlackboexFlow.validate/1`**
  (start+end+edge, em `definition_pipeline_test.exs`). Reutilize-a para qualquer
  e2e de flow que precise aplicar artefato via `Flows.record_ai_edit`.
- **Async chain roda em Task fora do processo de teste** → use `Mox.set_mox_global()`
  e `use ...DataCase, async: false` nos testes e2e de agente.
- **`mix format`/`credo` precisam rodar da RAIZ do umbrella** (plugin
  `Phoenix.LiveView.HTMLFormatter` não resolve dentro de `apps/blackboex`).
- **Tópicos PubSub do Flow:** `flow_agent:run:#{run_id}` e `flow_agent:flow:#{flow_id}`.
  Mensagens: `{:run_started, %{run_id, run_type, flow_id}}`,
  `{:run_completed, %{kind: :edit|:explain, definition?, summary?, answer?, run_id, run?}}`,
  `{:run_failed, %{reason, run_id}}`. (Vão precisar virar o vocabulário unificado na Fase 3.)

---

## Iterações (mais recente no topo)

### 2026-06-08 — Fase 3+4+5 (disruptiva) — CUTOVER Project (ÚLTIMA família) — status: done
- **Fatia:** 5ª e ÚLTIMA família. Com ela, TODAS as 5 famílias estão no runtime/
  modelo unificado. Diferente das outras: o Project é o META-ORQUESTRADOR e NÃO
  tem pipeline de LLM/Session (o planner é SÍNCRONO). Logo foi um cutover do
  MODELO DE CONVERSA apenas — `ProjectConversations` → `AgentConversations`
  (subject_type `:project`), SEM adapter/Engine/Session.
- **Fronteira arquitetural respeitada:** o runtime do orquestrador PERMANECE —
  `ProjectAgent.{KickoffWorker,PlanRunnerWorker,RecoveryWorker}` na fila
  `:project_orchestration` + cron do RecoveryWorker + tópicos PubSub
  `project_plan:#{plan_id}`/`project_plan:project:#{project_id}` (eventos de
  ciclo-de-vida do plano, NÃO streaming de run — não são `Agents.Topics`). Só a
  PERSISTÊNCIA da conversa do planner migrou.
- **Migrado:** `project_agent.ex` (start_planning → AgentConversations subject
  :project, retorna `{:ok, AgentConversation, AgentRun}`), `project_agent/
  {kickoff_worker,plan_runner_worker,broadcast_adapter}.ex` (get_or_create/
  create_run/append_event/mark_running/complete/fail/get_run via AgentConversations,
  event_types/statuses ATOM — `:plan` run_type, `:plan_drafted`/`:task_completed`/
  etc., `"canceled"`→`:cancelled`), `project_agent_live/index.ex` (history/new_chat
  com subject map). `plans/plan.ex` `belongs_to :run` → `AgentRun` + `plan_queries`
  joins; migration `20260608040000` re-aponta `plans.run_id` → `agent_runs` e dropa
  `project_*`.
- **Seam transitório REMOVIDO:** `recovery_worker.normalize_run_status/1` (atom→
  string) sumiu — agora que TODOS os child runs são `AgentRun` átomo, o
  terminal/translate opera direto no átomo (`[:completed,:failed,:cancelled]`).
- **DELETADO:** `project_conversations.ex` + dir (schemas/queries/AGENTS) +
  fixtures + testes de facade/schema (cobertos pelo suite unificado) + imports +
  rows do CLAUDE.md. Tabelas `project_*` dropadas.
- **Verificação (INDEPENDENTE, re-rodada por mim):** `mix compile
  --warnings-as-errors` = 0 (os diagnostics stale de `ProjectConversations` eram
  cache do editor — o build está limpo). `make test` → TEST_EXIT=0 (domain 2477/0,
  web 1150/0). `make lint` → LINT_EXIT=0 (credo 6288 mods/funs 0 issues, dialyzer
  10/10 baseline, prettier). Sweep: `ProjectConversations` GONE; sem refs de código
  órfãs (1 comentário stale em project_agent/AGENTS.md:73 corrigido depois).
- **Aprendizado:** o Project provou que "família de conversa" ≠ "runtime de agente".
  As 4 primeiras eram ambos (chat → pipeline → artefato). O Project só tinha a
  CONVERSA — o "runtime" dele é orquestração (workers Oban + planner síncrono), que
  é ortogonal ao runtime de agente unificado. Unificar o modelo de dados sem tocar
  no runtime do orquestrador foi a leitura correta (o plano §2.2.d já dizia
  "planner/plan_runner/recovery permanecem").
- **Próxima fatia (FASE FINAL — limpeza, NÃO é mais cutover de família):** (1) squash
  das migrations num baseline único (pré-launch, sem dados — o plano permite §0.4);
  (2) AGENTS.md global consolidado descrevendo o estado-alvo único; (3) varrer
  filas/sups Oban órfãos remanescentes. OPCIONAL (divergência do plano §2.3/Fase 4):
  consolidar os 5 `*ChatPanel` num único `Editor.AgentChat` (LiveComponent + hook +
  `Phoenix.LiveView.stream`) — não feito; cada editor manteve seu painel repontado.

### 2026-06-08 — Fase 3+4+5 (disruptiva) — CUTOVER API END-TO-END — status: done
- **Fatia:** a família MAIS complexa, migrada de ponta a ponta para o runtime
  `Agents.*` e o caminho antigo DELETADO. 4ª de 5 famílias. Opção (A) do usuário.
  Prova que o runtime unificado é um SUPERSET real — cobre desde o mais simples
  (playground) até o mais complexo (API multi-file + tool calls + proposals).
- **Como a API coube SEM mudar o contrato do Adapter (fat adapter):**
  - `Agents.Adapters.Api` + `Agents.Adapters.Api.PipelineBridge` (porta o antigo
    `Agent.Session.{StreamManager,EventTranslator}`): `run_pipeline` constrói um
    broadcast_fn que persiste AgentEvents unificados (tool_call/tool_result, usando
    as colunas tool_* que o schema JÁ tinha — era superset by design) e faz
    broadcast das mensagens ricas (`:agent_action`/`:tool_result`/`:file_*`/
    `:manifest_ready`/`:agent_streaming`) no tópico de run unificado; reusa o
    `CodePipeline`/`pipeline/`/`SchemaRegistration` SEM mudança. `apply_result`
    faz o trabalho multi-entidade (generation: upsert ApiFiles + update Api +
    ApiVersion + register schema; edit: cria ApiEditProposal, NÃO aplica) e
    devolve um MAP simples de extras (`status`/`api_version_id`/`proposal_id`/
    `code`/`test_code`).
  - **Enhancement genérico no `Agents.ChainRunner`** (mínimo, beneficia todos):
    no sucesso, faz merge de um `applied` MAP-SIMPLES no `output` + no result do
    broadcast `:agent_run_completed`, e honra `applied[:status]` (partial!) +
    `applied[:api_version_id]`. Adapters que devolvem struct/atom (playground/
    page/flow) não contribuem nada — `applied_extra/1` ignora structs.
  - **Callback opcional `Adapter.on_failure/2`** (chamado pelo handle_chain_failure):
    a API o usa p/ virar `Api.generation_status` "failed" + validation_report.
    No-op nas outras famílias (function_exported? check).
  - `Agent.start_generation/3`/`start_edit/3` → `Engine.start(ApiAdapter, ...,
    run_type: :generation|:edit)` (generate-vs-edit é escolha explícita do caller,
    via opts), preservando o retorno `{:ok, api_id}` + mark generation_status.
- **Acoplamento mais amplo que o runtime (resolvido):** o schema unificado já era
  superset (AgentEvent tem tool_*; AgentRun tem iteration_count/model/
  api_version_id/input/output/status :partial). Repontados p/ AgentConversations/
  AgentRun/AgentConversation: `apis/api.ex` (has_one :conversation),
  `apis/api_edit_proposal.ex` (belongs_to :run + FK migration p/ agent_runs),
  `apis/edit_proposals.ex` (get_run/append_event/ensure_run_scope subject_id),
  `apis/dashboard_queries.ex` (stats de conversation/run agora org-wide, atom
  status), `agent/pipeline/budget.ex` (touch_run), e os 3 LiveResources admin
  Backpex (+ `admin_changeset/3` nos 3 schemas unificados) + dashboard_live aggregate.
- **DELETADO:** `conversations.ex` + `conversations/` (facade/3 schemas/queries/
  AGENTS); `agent/{kickoff_worker,recovery_worker,session,session/chain_runner,
  session/event_translator,session/stream_manager}.ex`; testes antigos da API;
  `conversations_fixtures.ex` + import. Removidas tabelas conversations/runs/events
  (drop migration `20260608030000`, re-pontando o FK `api_edit_proposals.run_id`
  → agent_runs). Removida fila Oban `:generation` + cron `Agent.RecoveryWorker` +
  sups `Agent.SessionRegistry`/`SessionSupervisor`. MANTIDOS (reusados): `agent/
  {code_pipeline,fix_prompts}.ex` + `agent/pipeline/*` + `agent/session/
  schema_registration.ex` + seus testes.
- **chat_live.ex migrado** preservando a UX de pipeline (3 painéis, streaming,
  tool steps, file manifest, proposal review): tópicos unificados, terminal
  `:agent_run_completed`(result map, status ATOM)/`:agent_run_failed`,
  `AgentConversations` p/ history/cancel; handlers `:step_*`/`:tool_started`/
  `:guardrail`/`:agent_message` mortos removidos (o bridge não os emite).
- **BUG PRÉ-EXISTENTE consertado (ownership):** o `Agents.Adapters.Playground.
  apply_result` devolvia o `%{playground:, snapshot:}` map do `record_ai_edit/3`
  — um MAP simples de structs Ecto. O enhancement de merge do ChainRunner
  (acima) o teria mergeado no `output` jsonb → `Jason.Encoder` falharia e o
  `:agent_run_completed` nunca dispararia. Fix: o adapter colapsa p/ o struct
  `%Playground{}` (ignorado pelo `applied_extra/1`), alinhando ao contrato
  page/flow. Causa-raiz, não deflexão.
- **Verificação (INDEPENDENTE, re-rodada por mim após o executor):** `make test`
  → TEST_EXIT=0 (domain 2509/0, web 1150/0). `make lint` → LINT_EXIT=0 (credo 6358
  mods/funs 0 issues, dialyzer passed 10/10 baseline, eslint/prettier). Sweep de
  refs órfãs: nenhuma referência de CÓDIGO a módulos deletados (só comentários
  históricos + o `Agents.KickoffWorker` unificado correto).
- **Aprendizados:**
  - **O schema unificado foi desenhado como superset PARA a API** — AgentEvent já
    tinha tool_name/tool_input/tool_output/tool_success/code_snapshot/test_snapshot
    e os event_types tool_call/tool_result/status_change; AgentRun já tinha
    iteration_count/model/api_version_id/input/output/status :partial. Isso
    de-riscou enormemente: persistência mapeou 1:1.
  - **O fat adapter prova o contrato:** eventos intermediários + artefato
    multi-entidade + edit-as-proposal couberam SEM mudar Engine/Session/
    KickoffWorker. As 2 únicas mudanças no runtime compartilhado (merge de applied
    map + on_failure opcional) são generalizações limpas que beneficiam todos.
  - **Generalizar o runtime expõe latências:** o merge de applied-map revelou que
    o playground devolvia um map de structs — só não quebrava porque o `applied`
    era ignorado antes. Toda generalização do core deve re-verificar os
    consumidores existentes.
  - **Acoplamento de dados > acoplamento de runtime:** o maior susto não foi o
    runtime (cabe no adapter) e sim o schema/queries do contexto `Apis`
    (ApiEditProposal FK→runs, dashboard analytics, has_one conversation) + admin
    Backpex. Mapear TODO o `Conversations.`/FK antes de deletar foi essencial.
- **Próxima/última fatia (família Project — meta-orquestrador):** migrar
  `ProjectConversations` + `ProjectAgent.{KickoffWorker,Session?}` p/ o unificado
  (ou avaliar se o Project é caso especial — ele orquestra as outras famílias via
  PlanRunnerWorker/BroadcastAdapter/RecoveryWorker, que já estão unificados). Ao
  migrar a última, REMOVER as costuras transitórias do orquestrador
  (`normalize_run_status/1` no recovery_worker vira trivial; o
  `BroadcastAdapter.translate_message` já só tem `:agent_run_*`). Limpar
  comentários stale (`planner.ex:22` menciona `Agent.RecoveryWorker` deletado;
  `project_conversations.ex:13` menciona `Conversations`). Depois: squash de
  migrations + AGENTS.md global + remover filas/sups órfãos remanescentes.

### 2026-06-08 — Família API — DECISÃO: opção (A) unificação completa disruptiva
- **Veredito do usuário:** "Full unify (disruptive)" — fat adapter (run_pipeline
  persiste eventos intermediários como AgentEvents unificados + broadcast das
  mensagens ricas no tópico de run; apply_result faz o trabalho multi-entidade /
  cria a proposal), migrar chat_live preservando a UX de pipeline, DELETAR
  Conversations + Agent runtime + tabelas conversations/runs/events. Em execução.

### 2026-06-08 — Família API — AVALIAÇÃO — status: ASSESS → RESOLVIDO (opção A acima)
- **Fatia tentada:** migrar a família API (`Blackboex.Agent` + `Conversations`)
  para o runtime unificado. NÃO escrevi código — avaliação primeiro, conforme o
  protocolo pré-registrado ("se o acoplamento for grande demais, registrar BLOCKED
  com opções em vez de forçar").
- **Achado:** a API é QUALITATIVAMENTE diferente das 3 já migradas (flow/page/
  playground eram chat single-shot → 1 artefato). A API tem:
  1. **Eventos intermediários DURANTE o run** — persiste `tool_call`/`tool_result`
     por passo (plan→generate→format→compile→lint→test→docs) e faz broadcast de
     `:agent_action`/`:tool_result`/`:step_started`/`:file_started`/`:manifest_ready`.
     O StreamManager unificado só conhece `:agent_delta` (tokens).
  2. **Artefato multi-entidade** (não um `apply_result`): generation = upsert N
     ApiFiles + update Api + create ApiVersion + compile + register schema. Edit =
     cria `ApiEditProposal` (NÃO aplica — espera aceite do usuário).
  3. **Infra própria**: fila `:generation` (max_attempts 5, timeout 7min), tópicos
     `run:#{id}` + `api:#{id}`, schema `Conversations.Run` com colunas tipadas
     (config/model/final_code/final_test_code/api_version_id/iteration_count) e
     `Event` com campos de tool (tool_name/tool_input/tool_output/tool_success).
  4. **UI rica** (`api_live/edit/chat_live.ex`, ~1100 linhas, ~16 tipos de
     mensagem) que visualiza o pipeline passo-a-passo.
- **Viabilidade:** É migrável SEM mudar o contrato do Adapter — o adapter pode (a)
  no `run_pipeline` construir um broadcast_fn que persiste AgentEvents unificados
  (o enum event_type já é superset: tool_call/tool_result/code_snapshot/...) e faz
  broadcast das mensagens ricas no tópico de run unificado, e (b) no `apply_result`
  fazer o trabalho multi-entidade (generation) ou criar a proposal (edit),
  devolvendo metadados p/ o `output` jsonb. Mas é a MAIOR e mais arriscada fatia,
  mexe em código que 3 famílias já dependem, e a chat_live precisa migrar
  preservando a UX de pipeline.
- **Decisão do usuário pedida (3 opções):** (A) unificação completa disruptiva
  (fat adapter + migrar chat_live preservando UX + DELETAR Conversations/Agent/
  tabelas) — fiel ao "uma forma só", maior esforço/risco; (B) unificar só o MODELO
  de dados (API passa a usar tabelas agent_* via AgentConversations) mantendo o
  runtime/UI bespoke — dropa as tabelas conversations/runs/events duplicadas mas
  mantém 2 runtimes; (C) manter a API separada e seguir p/ o Project (orquestrador,
  última peça) — pragmático, não é "uma forma só".
- **Estado do repo:** VERDE (fatia Flow). Nada alterado nesta avaliação além deste
  log. AGUARDA escolha A/B/C.

### 2026-06-08 — Fase 3+4+5 (disruptiva) — CUTOVER Flow END-TO-END — status: done
- **Fatia:** família Flow migrada de ponta a ponta para o runtime `Agents.*` e o
  caminho antigo DELETADO. 3ª família; pipeline mais rico (edit vs explain).
- **A diferença central — edit vs explain (decidida pelo LLM, não pelo run_type):**
  resposta com fence `~~~json` = **edit** (gera `definition`), prosa pura =
  **explain** (resposta, sem artefato). O `DefinitionPipeline` devolve
  `%{kind: :edit, definition, summary, ...}` ou `%{kind: :explain, answer, ...}`.
  Para caber no runtime genérico (que SEMPRE usa `result[:summary]` p/ o evento
  completed + `run_summary`, e grava `output = result − summary/tokens`), o
  `run_pipeline/3` NORMALIZA o explain p/ carregar `summary: answer`.
  `apply_result/2` aplica a definition no edit e é NO-OP no explain
  (`{:ok, :no_artifact}`). `output` jsonb fica `%{kind: :edit, definition}` ou
  `%{kind: :explain, answer}`; o broadcast `:agent_run_completed` carrega o result
  completo → a LiveView recarrega o canvas (edit) ou só mostra a resposta (explain).
- **Streaming com 2 kinds:** o parser (4 estados, portado fiel do StreamManager
  antigo, com guarda UTF-8 `safe_binary_part`) emite `kind: :definition` (dentro
  do fence JSON) ou `kind: :explain` (prosa, após threshold de 40 bytes, tirando
  `Answer:`). A LiveView mapeia p/ `current_stream_mode :edit | :explain`.
- **Arquivos criados:**
  - `lib/blackboex/agents/adapters/flow.ex` (`Agents.Adapters.Flow`): subject
    `:flow`, timeout 3min, authorize = org-match **+ pré-flight de tamanho da
    definition** (>100KB → `:definition_too_large`/`:definition_invalid`, dobrado
    no authorize por ser a ÚNICA costura que vê o subject antes do enqueue),
    load_subject `Flows.get_flow/2`, build_run_args generate/edit (`input: %{}`),
    run_pipeline lê definition FRESCA + DefinitionPipeline.run + normalize_result,
    apply_result edit/explain, parser definition/explain.
  - migration `20260608020000_drop_flow_conversation_tables.exs`.
  - testes: `agents/adapters/flow_test.exs` (parser), reescrito
    `flow_agent_integration_test.exs` (start/3 + edit e2e + explain e2e answer-only
    + failure + cancel).
- **Arquivos editados:** `flow_agent.ex` → fachada fina `Engine.start(FlowAdapter)`;
  `flow_agent/definition_pipeline.ex` → alias `Agents.StreamManager`;
  `flow_live/edit.ex` → tópicos/mensagens unificados (agent_run_started/agent_delta
  kind definition+explain/agent_run_completed kind edit+explain/agent_run_failed),
  `AgentConversations` p/ load/cancel/new_chat, `:forbidden`→`:unauthorized`
  (removido tb o clause morto `:limit_exceeded`); orquestrador Project
  (broadcast_adapter flow topic_for→run topic; **REMOVIDOS os clauses LEGADOS
  `:run_completed`/`:run_failed` do translate_message — agora mortos, só a API
  segue em `:agent_completed`/`:agent_failed`**; plan_runner_worker flow→
  AgentsKickoffWorker+FlowAdapter; recovery_worker flow→AgentConversations);
  `application.ex` (sups FlowAgent removidos), `config.exs` (fila `flow_agent`
  removida).
- **DELETADO:** `flow_conversations.ex` + `flow_conversations/` (3 schemas+queries+
  AGENTS); `flow_agent/{session,chain_runner,kickoff_worker,stream_manager}.ex`;
  `flow_conversations_test.exs`; `flow_agent_test.exs`; `flow_agent/{chain_runner,
  kickoff_worker,session,stream_manager}_test.exs`; `flow_conversations_fixtures.ex`.
  Removidos imports + row do CLAUDE.md. Removidas tabelas `flow_*` (drop migration).
  MANTIDOS (reusados): `flow_agent/{auto_layout,definition_parser,definition_pipeline,
  prompts}.ex` (+ prompts/examples.ex) + seus testes.
- **Testes do orquestrador atualizados:** broadcast_adapter_test (flow run topic;
  os 2 testes dos clauses legados `:run_*` viraram testes do vocabulário unificado
  `:agent_run_*`), plan_runner_worker_test (flow→AgentsKickoffWorker/subject_id).
  Docs: flow_agent/AGENTS.md reescrito, flows/AGENTS.md (record_ai_edit "called
  from Agents.Adapters.Flow"), project_agent/AGENTS.md (flow row unificada).
- **Verificação:** `make test` (SOZINHO) → TEST_EXIT=0 (domain 2619/0, web 1155/0).
  `make lint` (SOZINHO) → LINT_EXIT=0 (credo 0, dialyzer passed 10 skipped, eslint/
  prettier) após `mix format` da raiz. Suítes-alvo: agents+flow+project domain =
  146/0; flow web chat = 17/0.
- **Aprendizados:**
  - **A 1ª família com 2 kinds de resultado validou a generalização do `result`
    map.** Em vez de o ChainRunner saber de flow, o ADAPTER conforma o result ao
    contrato genérico (`:summary` sempre presente; `apply_result` decide aplicar ou
    não). O `output` jsonb absorve `kind`/`definition`/`answer` naturalmente. Isso
    confirma que famílias futuras com formas variadas cabem sem tocar o runtime.
  - **Pré-flight family-specific (tamanho da definition) vai no `authorize/3`** — é
    o único hook que vê o subject antes do enqueue no Engine. Semanticamente é
    "pode iniciar?", então é um lar aceitável (documentado).
  - **Migrar a 3ª família matou código no orquestrador:** os clauses `:run_*` do
    translate_message só existiam p/ flow/page/playground legados; com os 3
    unificados, viraram código morto e saíram (sobra só a API em `:agent_*`).
    Confirma a previsão de que as costuras transitórias somem conforme as famílias
    migram. Quando a API migrar, sobra só `:agent_run_*` + a costura some de vez.
  - **`:forbidden`→`:unauthorized`:** o Engine padroniza auth em `:unauthorized`
    (missing-user); manter `:forbidden` só p/ flow seria inconsistente. Unifiquei o
    flow em `:unauthorized` (LV + testes atualizados) — "uma forma só".
  - **Parser split-fence inclui o `\n` antes do close fence** no conteúdo emitido
    (igual page/playground) — ajustar asserts de teste.
- **Próxima fatia (família API — penúltima):** a MAIS complexa. Difere das outras:
  multi-arquivo (ApiFile + ApiVersion), tool calls, pipeline com loop
  plan→generate→format→compile→test, timeout 7min (não 3), fila `:generation`
  (não `:agents`), worker `Agent.KickoffWorker` com `unique: [keys: [:api_id,
  :run_type], period: 30]`, broadcasts no tópico de RUN (`run:#{id}`) com
  `:agent_completed`/`:agent_failed` + `:agent_started`/`:agent_action`, e o
  `:agent_run_started` no tópico `api:#{id}`. O artefato NÃO é um único campo —
  cria ApiVersion + upsert de ApiFiles + registra schema. A `Conversations` facade
  (api) tem mais campos. AVALIAR se o adapter unificado comporta o pipeline da API
  ou se a API fica como caso especial até o fim (o Project é o meta-orquestrador e
  fica por último de qualquer forma). Reler `agent/` (Session, ChainRunner,
  CodePipeline, KickoffWorker), `conversations.ex` e `agent/AGENTS.md` antes.
  Se o acoplamento da API for grande demais p/ um adapter, registrar BLOCKED com
  opções (como foi feito na Fase 2) em vez de forçar.

### 2026-06-08 — Fase 3+4+5 (disruptiva) — CUTOVER Page END-TO-END — status: done
- **Fatia:** família Page migrada de ponta a ponta para o runtime `Agents.*` e o
  caminho antigo DELETADO. Mesmo padrão validado no Playground; o Page é
  estruturalmente idêntico, com 3 diferenças tratadas:
  (1) artefato = markdown `content` (não `code`); (2) `Pages.record_ai_edit/3`
  recebe um SCOPE `%{organization: %{id}}` (não `content_before`); (3) o
  `content_before` (até ~1MB) NÃO vai no `input`/args do Oban — o `run_pipeline`
  lê o conteúdo FRESCO do banco via `load_subject` (evita inchar a fila e usa
  sempre o conteúdo mais recente).
- **Arquivos criados:**
  - `lib/blackboex/agents/adapters/page.ex` (`Agents.Adapters.Page`): subject_type
    `:page`, timeout 3min, authorize org-match, load_subject `Pages.get_page/2`,
    build_run_args (generate/edit, `input: %{}`), run_pipeline (conteúdo fresco →
    `ContentPipeline.run`), apply_result `Pages.record_ai_edit(page, content,
    %{organization: %{id: run.organization_id}})`; fence parser markdown PURO
    (`~~~markdown`/```` ``` ````, tilde+backtick) emitindo `kind: :content`.
  - migration `20260608010000_drop_page_conversation_tables.exs` (dropa
    page_events/runs/conversations; `down` levanta).
  - testes: `agents/adapters/page_test.exs` (parser), reescrito
    `page_agent_integration_test.exs` (runtime unificado, inclui describe
    `PageAgent.start/3` que substitui o `page_agent_test.exs` deletado — mesmo
    padrão do Playground).
- **Arquivos editados (entrypoint + acoplamento + web):**
  - `page_agent.ex` → fachada fina: `start/3` delega a `Engine.start(PageAdapter, ...)`.
  - `page_agent/content_pipeline.ex` → alias `Agents.StreamManager`.
  - `page_live/edit.ex` → subscreve subject topic; handlers unificados
    `:agent_run_started`/`:agent_delta` (kind :content + catch-all)/
    `:agent_run_completed` (result.content+summary)/`:agent_run_failed`
    (mensagem GENÉRICA "Agent failed. Try again." — preserva a UX do page, NÃO
    ecoa o reason); lê via `AgentConversations`; cancel/new_chat via
    `AgentConversations`; unsubscribe via `Topics.run_topic`; event_types átomo.
  - Project orchestrator: `broadcast_adapter.ex` (page `topic_for` →
    `Topics.run_topic` via `child_run_id`; removidos `plan_organization_id/1` +
    aliases `Repo`/`Project` agora mortos; tabela do moduledoc atualizada),
    `plan_runner_worker.ex` (dispatch page → `AgentsKickoffWorker` com args
    unificados + alias `PageAdapter`; removido alias `PageKickoffWorker`),
    `recovery_worker.ex` (page resolve via `AgentConversations.get_run`; removido
    alias `PageConversations`).
  - `application.ex` (removidos `PageAgent.SessionRegistry`/`SessionSupervisor`),
    `config/config.exs` (removida fila `page_agent: 5`).
- **DELETADO (caminho antigo da família):** `page_conversations.ex` +
  `page_conversations/` (3 schemas + queries + AGENTS.md); `page_agent/{session,
  chain_runner,kickoff_worker,stream_manager}.ex`; `page_conversations_test.exs` +
  `page_conversations/` test dir; `page_agent/{chain_runner,kickoff_worker,session,
  stream_manager}_test.exs`; `page_agent_test.exs`; `page_conversations_fixtures.ex`
  + `fixtures/page_conversations_fixtures_test.exs` (órfão). Removidos imports em
  `data_case.ex`/`conn_case.ex` + row do `CLAUDE.md`. Removidas as 3 tabelas
  `page_*` (migration drop). MANTIDOS (reusados pelo adapter): `page_agent/
  {content_pipeline,content_parser,prompts}.ex` + seus testes.
- **Testes atualizados (orquestrador transitório):** `broadcast_adapter_test.exs`
  (2 testes de topic org-scoped do page → 1 teste de run topic unificado),
  `plan_runner_worker_test.exs` (page → `AgentsKickoffWorker`/`subject_id`;
  `child_worker("page")` → unified). Docs: `pages/AGENTS.md` (record_ai_edit
  "called from Agents.Adapters.Page"), `project_agent/AGENTS.md` (page+playground
  rows unificadas).
- **Verificação:** `make test` (SOZINHO) → TEST_EXIT=0 (domain 2676/0, web 1155/0).
  `make lint` (SOZINHO) → LINT_EXIT=0 (credo 0, dialyzer passed 10 skipped baseline,
  eslint/prettier OK) — após `mix format` da raiz (2 linhas longas no adapter +
  integration test). Suítes-alvo: page domain + project_agent + page_agent units =
  112/0; page web (edit + edit_chat) = 31/0.
- **Aprendizados:**
  - **Adapter é a ÚNICA costura — reconfirmado no 2º consumidor.** Migrar o Page
    não tocou em `Engine`/`Session`/`ChainRunner`/`KickoffWorker`/`StreamManager`.
  - **`record_ai_edit` do Page usa scope, não content_before** — diferença real de
    contrato vs o Playground (que passa `code_before`); o adapter constrói
    `%{organization: %{id: run.organization_id}}` (sempre casa, pois o run é do
    subject daquele org — IDOR defense-in-depth redundante mas barato).
  - **Conteúdo grande NÃO no input:** a generalização do Engine põe `input` nos
    args do Oban; pra page (1MB) isso inchava a fila. Solução limpa: `input: %{}` +
    `run_pipeline` lê fresco. Confirma que o adapter pode decidir o que persistir
    no `input` vs reidratar do banco.
  - **Remover a costura org-derivation do page no orquestrador:** o page era a
    ÚNICA família que usava `topic_for/2` com derivação de org via plan (defesa
    contra params adulterados). Migrado pro run topic (UUID já é escopo
    suficiente), `plan_organization_id` virou código morto e saiu — junto com os
    2 testes de segurança org-scoped, substituídos por 1 teste de run topic.
  - **`make lint` flake de format**: 2 arquivos com linhas longas; `mix format` da
    RAIZ resolve. (não foi o flake de compilação paralela desta vez.)
- **Próxima fatia (família Flow):** mesmo padrão end-to-end. Flow tem o pipeline
  mais rico (`FlowAgent.DefinitionPipeline` faz `BlackboexFlow.validate/1`,
  run_types `edit`/`explain` com `kind: :edit|:explain`, artefato `definition`
  JSON + answer p/ explain). Tópicos legados `flow_agent:run:#{id}` +
  `flow_agent:flow:#{id}`, mensagens `:run_started`/`:run_completed` (com
  `kind`/`definition`/`answer`)/`:run_failed`. Passos: `Agents.Adapters.Flow`
  (reusa DefinitionPipeline/prompts; parse_stream_chunk p/ `:edit`/`:explain`) →
  `FlowAgent.start/*` → `Engine.start` → migrar a LiveView do flow editor →
  ajustar `broadcast_adapter.topic_for` flow (hoje `flow_agent:flow:#{flow_id}` via
  `target_artifact_id`) p/ run topic + dispatch do plan_runner_worker +
  recovery_worker → DELETAR `FlowConversations` + `flow_agent/{session,chain_runner,
  kickoff_worker,stream_manager}` + testes/fixtures → drop tabelas `flow_*` +
  remover fila/sups `flow_agent`. ATENÇÃO: o `:explain` não aplica artefato
  (answer-only) — o adapter precisa de um run_type que o ChainRunner trate (talvez
  apply_result no-op p/ explain, ou o ContentPipeline devolve answer no result e o
  web renderiza). Reler o flow_agent ContentPipeline/ChainRunner antes.

### 2026-06-08 — Fase 3+4+5 (disruptiva) — CUTOVER Playground END-TO-END — status: done
- **Fatia:** 2ª metade da migração Playground (task #2). Ligou o Playground ao
  runtime `Agents.*` (fundação da fatia anterior) e DELETOU todo o caminho antigo
  — sem código morto, sem coexistência "antigo+novo". Funde Fases 3+4+5 p/ a
  família Playground, conforme a decisão disruptiva do usuário.
- **Arquivos criados:**
  - `lib/blackboex/agents/adapters/playground.ex` (`Agents.Adapters.Playground`):
    subject_type `:playground`, timeout 3min, authorize por org-match, load_subject
    via `Playgrounds.get_playground/2`, build_run_args (generate/edit +
    `%{"code_before" => ...}`), run_pipeline → `CodePipeline.run`, apply_result via
    `Playgrounds.record_ai_edit/3`; fence parser PURO em `parse_stream_chunk/2`
    (realocado do StreamManager antigo) emitindo `kind: :code`.
  - migration `20260608000000_drop_playground_conversation_tables.exs` (dropa
    playground_events/runs/conversations; `down` levanta — forward-only).
  - testes: `agents/adapters/playground_test.exs` (parser), reescrito
    `playground_agent_integration_test.exs` (runtime unificado).
- **Arquivos editados (repontar entrypoint + acoplamento):**
  - `playground_agent.ex` → fachada fina: `start/3` delega a
    `Engine.start(PlaygroundAdapter, ...)`.
  - `playground_agent/code_pipeline.ex` → alias `Agents.StreamManager`.
  - `playground_live/edit.ex` → subscreve subject topic; handlers unificados
    `:agent_run_started`/`:agent_delta` (kind :code + catch-all)/`:agent_run_completed`
    (result.code)/`:agent_run_failed`; lê via `AgentConversations`; cancel via
    AgentConversations; event_types átomo.
  - Project orchestrator (polimorfia transitória atom|string até a última família):
    `recovery_worker.ex` (resolve child playground via `AgentConversations.get_run`
    + `normalize_run_status/1`), `broadcast_adapter.ex` (topic unificado via
    `Topics.run_topic` + `translate_message` multi-clause c/ vocabulário novo
    `:agent_run_completed`/`:agent_run_failed`), `plan_runner_worker.ex` (dispatch
    playground monta args unificados + enfileira `Agents.KickoffWorker`).
  - `application.ex` (removidos `PlaygroundAgent.SessionRegistry`/`SessionSupervisor`),
    `config/config.exs` (removida fila `playground_agent: 5`).
- **DELETADO (caminho antigo da família):** `playground_conversations.ex` +
  `playground_conversations/` (3 schemas + queries); `playground_agent/{session,
  chain_runner,kickoff_worker,stream_manager}.ex`; `playground_conversations_test.exs`;
  `playground_conversations_fixtures.ex`; `playground_agent/stream_manager_test.exs`.
  Removidas as 3 tabelas `playground_*` (migration drop). Removida row de fixture
  do `CLAUDE.md` + imports em `data_case.ex`/`conn_case.ex`.
- **TDD/validação:** `playground_agent_integration_test.exs` reescrito p/ o runtime
  unificado (Engine→KickoffWorker→Session→ChainRunner→AgentConversations); chat web
  `playground_live/edit_chat_test.exs` (13/0) com vocabulário unificado + status
  átomo `:cancelled`; adapter parser test; broadcast_adapter + plan_runner_worker +
  recovery_worker + tenancy atualizados p/ o tópico/worker/status unificados.
- **Verificação:** `make test` (SOZINHO) → TEST_EXIT=0 (full suite). `make lint`
  (SOZINHO) → LINT_EXIT=0 (após re-run p/ limpar o flake de compilação paralela;
  credo 0, dialyzer passed, prettier). Suítes-alvo verdes: agents/ + playground_agent/
  + integration + project_agent/ + tenancy = 109/0 domain; web chat 13/0;
  fundação 4/0.
- **Aprendizados:**
  - **Adapter é a ÚNICA costura por-família** — confirmado: migrar o Playground não
    exigiu mudar `Engine`/`Session`/`ChainRunner`/`KickoffWorker`, só escrever o
    adapter + repontar entrypoint + web. A fundação se provou no 1º consumidor real.
  - **Parser de stream split-fence não retrata:** o fence parser (porta fiel) não
    consegue "desfazer" um close fence partido entre chunks; o código autoritativo
    vem do `CodeParser` sobre o conteúdo completo. Teste do parser deve usar token
    de close intacto (`\n````).
  - **Polimorfia atom|string do orquestrador é transitória:** enquanto famílias
    coexistem (Playground migrado, demais ainda no modelo antigo), o Project precisa
    de `normalize_run_status/1` (atom|string→string) e de `translate_message`
    multi-clause cobrindo AMBOS vocabulários. Essas costuras saem quando a ÚLTIMA
    família migrar.
  - **`make lint` flake de compilação paralela** reconfirmado — re-rodar SOZINHO
    antes de concluir.
- **Próxima fatia (família Page):** mesmo padrão end-to-end —
  `Agents.Adapters.Page` (reusa `PageAgent.ContentPipeline`/prompts; fence/delta
  parser p/ `content_delta`) → repontar `PageAgent.start/*` p/ `Engine.start` →
  migrar a LiveView de páginas p/ tópicos unificados + `AgentConversations` (event
  types átomo) → ajustar o dispatch/topic do Project p/ `page` (hoje
  `page_agent:#{org}:page:#{id}` em `broadcast_adapter.topic_for`) → DELETAR
  `PageConversations` (facade/schemas/queries) + `page_agent/{session,chain_runner,
  kickoff_worker,stream_manager}` + testes/fixtures antigos → migration drop das
  tabelas `page_*` → remover fila/sups antigos do page. `make test`/`make lint`
  verdes ao fim.

### 2026-06-08 — Fase 3 (disruptiva) — FUNDAÇÃO `Agents.*` runtime — status: done
- **Fatia:** keystone compartilhado que TODAS as 5 famílias vão consumir (1/2 da
  migração Playground). A próxima fatia liga o Playground e DELETA o caminho antigo.
- **Arquivos criados:** `lib/blackboex/agents/{topics,adapter,stream_manager,
  session,chain_runner,kickoff_worker,engine}.ex` + `agents/AGENTS.md` +
  `test/blackboex/agents/engine_integration_test.exs`.
  Editados: `application.ex` (add `Agents.SessionRegistry` + `Agents.SessionSupervisor`
  max_children 200), `config/config.exs` (add fila Oban `agents: 10`).
- **Design (generalização fiel do runtime por-família):**
  - `Agents.Adapter` (behaviour) = ÚNICA costura por-família: subject_type,
    timeout_ms, authorize/3, load_subject/1, build_run_args/3 (run_type + input
    variante), run_pipeline/3 (reusa o pipeline existente; recebe token_sink),
    apply_result/2; opcionais initial_stream_state/0, parse_stream_chunk/2,
    flush_stream/1 (fence parser por família).
  - `Agents.Engine.start/5` = validate(msg) → adapter.authorize → scope_user_id →
    enfileira `Agents.KickoffWorker`. Porta `normalize_message`/`scope_user_id`/
    `normalize_insert_result` (agent_busy) do playground_agent.
  - `Agents.KickoffWorker` (Oban fila `:agents`, unique [subject_id] 30s):
    get_or_create_active_conversation → create_run (honra `run_id` pré-gerado p/ o
    Project) → evento user_message seq 0 → broadcast `:agent_run_started` no
    subject topic → `Agents.Session.start`. Resolve adapter por
    `String.to_existing_atom` + checagem de behaviour (NUNCA `to_atom`).
  - `Agents.Session` = PORT AS-IS do GenServer playground (timeout/kill_task/
    async_nolink sob `SandboxTaskSupervisor`), parametrizado por `adapter`
    (timeout via `adapter.timeout_ms()`), carrega só `run_id`+`adapter`.
  - `Agents.ChainRunner` = run_pipeline → on success: apply_result, evento
    `:completed`, complete_run (artefato vai em `output` jsonb, não colunas
    nomeadas), increment_conversation_stats, broadcast `:agent_run_completed`;
    on failure: evento `:failed`, fail_run, `:agent_run_failed`. Skip se run
    `:cancelled`. Porta o `format_error` (sanitiza erro técnico).
  - `Agents.StreamManager` = buffer genérico em process dict → `:agent_delta`;
    fence parsing delegado a `adapter.parse_stream_chunk/2`; `flush_remaining/1`
    mantém assinatura de 1 arg (pipelines reusados chamam assim).
  - `Agents.Topics` = vocabulário PubSub unificado (`agent:run:<id>` /
    `agent:subject:<type>:<id>` + 4 tuplas).
- **TDD/validação:** `engine_integration_test.exs` dirige a FUNDAÇÃO inteira via um
  StubAdapter (subject :playground real, pipeline stub block-then-release, sem
  LLM): Engine.start → :agents → KickoffWorker → Session → ChainRunner →
  StreamManager → AgentConversations. Asserta lifecycle (run completed, output,
  tokens), eventos (user_message seq0 + completed), broadcasts unificados
  (:agent_run_started/:agent_run_completed/:agent_run_failed), circuit breaker
  aberto, authz e validação de msg. 4 tests, 0 failures.
- **Verificação:** `make test` (SOZINHO) → TEST_EXIT=0 (full suite). `make lint`
  (SOZINHO) → LINT_EXIT=0 (credo 0 issues, dialyzer passed, prettier). Arquivos
  previamente-flaky (ContentPipeline/DocGenerator) confirmados verdes isolados.
- **Notas:** a fundação ainda não tem consumidor de PRODUÇÃO (só o teste) — será
  consumida na PRÓXIMA fatia (Playground). Não é código morto: é o keystone e já
  está exercitada e2e. As filas/sups antigas (playground_agent etc.) permanecem
  até a deleção por-família.
- **Próxima fatia (task #2):** `Agents.Adapters.Playground` (reusa CodePipeline/
  CodeParser/Prompts; realoca o fence parser do StreamManager antigo p/
  parse_stream_chunk) → repontar `PlaygroundAgent.start/3` p/ `Engine.start` →
  migrar `playground_live/edit.ex` (tópicos/mensagens/AgentConversations + event
  types atom) → consertar acoplamento do Project (plan_runner_worker dispatch,
  broadcast_adapter topic+translate, recovery_worker AgentConversations + status
  atom; usar seam `normalize_run_status/1` p/ a polimorfia transitória atom|string
  do orquestrador, conforme addendum do architect) → DELETAR
  PlaygroundConversations (facade/3 schemas/queries) + playground_agent/{session,
  chain_runner,kickoff_worker,stream_manager} + testes/fixtures antigos → migration
  drop das 3 tabelas playground_* → remover fila `playground_agent` + sups antigos.

### 2026-06-08 — DECISÃO do usuário: unificação DISRUPTIVA (sem shims)
- **Veredito do usuário** (sobre o BLOCKED abaixo): "precisamos ser disruptivos,
  não quero código covarde, só pode haver UMA forma de fazer nessa plataforma,
  faça o refactor necessário SEM deixar código morto, não seja preguiçoso ou
  superficial."
- **Interpretação → nova diretriz para o resto do plano:** NÃO criar shims/
  dual-write/translation. Estado-alvo = UM único modelo de conversa
  (`AgentConversations`) + UM runtime (`Agents.Engine` + adapters) + UM chat.
  Migrar cada família AGENTE de ponta a ponta para o modelo unificado e **DELETAR**
  o caminho antigo daquela família (facade + schemas + queries + testes por-família
  + runtime duplicado + tabela antiga) na MESMA fatia — nunca deixar "antigo +
  novo" coexistindo (= sem código morto). Isso funde Fases 3+4+5 por-família.
  Regra de ouro do plano original (manter antigo até Fase 5) fica REVOGADA pela
  decisão do usuário: pré-launch, sem dados, `make db.reset` à vontade.
- **Sequência:** uma família por fatia (verificável), ordem Playground → Page →
  Flow → API → Project. Cada fatia: (1) infra `Agents.*` compartilhada conforme
  necessária; (2) adapter da família reusando pipeline/prompts existentes;
  (3) entrypoint público → Engine, persistindo via `AgentConversations`;
  (4) LiveView migrada p/ tópicos unificados + leitura via `AgentConversations`;
  (5) DELETE do caminho antigo da família + drop da tabela. `make test`/`make lint`
  verdes ao fim de cada família.

### 2026-06-07 — Fase 2 passo 5 (shims) — status: BLOCKED ⛔ → RESOLVIDO por decisão (acima)
- **Fatia tentada:** reescrever as 5 facades antigas como shims finos delegando a
  `AgentConversations` (tabelas `agent_*`), conforme plano §2 passo 5.
- **NÃO escrevi código.** Bloqueado porque a abordagem "shim fino" do plano é
  inviável sem uma decisão estrutural — o plano subestimou o acoplamento.
- **Evidência (verificada no código real):**
  - Os testes das facades antigas afirmam **tipo do struct antigo**
    (`%FlowRun{}`, `%PlaygroundRun{}`), **campos family-specific**
    (`definition_before/after`, `code_before/after`, content_*), **status STRING**
    (`"running"`/`"completed"`/`"canceled"` L-simples), e fazem
    `Repo.reload!(run)` — que lê a **TABELA ANTIGA**.
  - O modelo novo `AgentRun` usa `input`/`output` jsonb (não definition_after/
    code_after), `status` como **átomo** Ecto.Enum, e `:cancelled` (LL dobrado)
    p/ run + `:canceled` p/ evento.
  - O **runtime** (Fase 3 ainda não feita) lê/escreve campos antigos via as
    facades antigas (ex.: `FlowAgent.ChainRunner` faz `complete_run(run,
    %{definition_after: def})` e lê `run.definition_after`; usa `get_run!`).
  - **Conflito fatal:** se o shim escreve em `agent_*`, a tabela antiga fica
    vazia → `Repo.reload!(old_struct)` (nos testes e possivelmente no runtime)
    falha; e o shim teria de devolver structs ANTIGOS traduzindo
    `input/output` jsonb ↔ campos nomeados + átomo↔string + `cancelled`↔`canceled`.
    Isso é uma camada de tradução pesada e bespoke por família, não um "shim fino",
    e invalida grande parte dos testes de schema por-família.
- **Opções (precisa de decisão — NÃO decidi sozinho):**
  - **(A) Shims com tradução completa** (plano literal §2): facades antigas
    delegam a `AgentConversations` e devolvem structs antigos via mapeamento
    bidirecional por família; trocar acessos `Repo.reload!`/`Repo.get` diretos;
    reescrever/afrouxar os testes de schema por-família. Alto esforço/risco; muito
    teste antigo vira inválido. Mantém a ordem do plano.
  - **(B) Adiar o cutover de dados para a Fase 3 (RECOMENDADO):** NÃO reescrever as
    facades antigas agora. Elas continuam nas tabelas antigas. O `AgentConversations`
    (já construído) passa a ser o caminho de escrita quando os **adapters do
    `Agents.Engine` (Fase 3)** o chamarem direto — que é o que a própria Fase 3 do
    plano já descreve ("plan_runner_worker despacha via Agents.Engine...";
    `AgentConversations.get_or_create_active_conversation`). Fase 2 encerra com
    migration+schemas+facade+fixtures (feitos). Baixo esforço/risco; evita a camada
    de tradução; desvia da redação "shims" do §2 mas casa com o acoplamento real.
    Pré-launch (sem dados) torna o cutover por-agente na Fase 3 trivial via
    `make db.reset`.
  - **(C) Dual-write:** facades antigas escrevem em AMBAS as tabelas (antigas p/
    manter testes/reload verdes + `agent_*` p/ popular o novo caminho). Redundante,
    sincronização de contadores frágil, temporário. Esforço médio, code smell.
- **Recomendação:** **(B)**. A Fase 3 reescreve o runtime de qualquer forma para
  usar o modelo unificado direto; construir shims-tradução na Fase 2 é trabalho
  jogado fora (removido na Fase 3) e arriscado. Manter as facades/tabelas antigas
  vivas até a Fase 5 (regra de ouro) e cortar por-agente na Fase 3.
- **Estado do repo:** VERDE (fatia anterior: `make test` + `make lint` 0). Nada
  alterado nesta iteração além deste log.
- **Próxima fatia:** AGUARDA decisão (A/B/C). Se (B): iniciar **Fase 3** —
  `Agents.Adapter` behaviour + `Agents.Engine`/`KickoffWorker`/`Session`/
  `ChainRunner`/`StreamManager`/`Topics` + 1º adapter (Playground, o mais simples),
  apontando o entrypoint para o Engine que persiste via `AgentConversations`.
  Marcar Fase 2 como concluída-com-ressalva (passo 5 reinterpretado como Fase 3).

### 2026-06-07 — Fase 2 — facade AgentConversations + Queries + fixtures — status: done
- **Fatia:** Fase 2, passos 3+4 (contexto facade + `*Queries` + fixtures). Falta
  só o passo 5 (shims das 5 facades antigas delegando p/ AgentConversations) p/
  fechar a Fase 2.
- **Arquivos:**
  - criado `lib/blackboex/agent_conversations.ex` (facade, ~20 funções)
  - criado `lib/blackboex/agent_conversations/agent_conversation_queries.ex`
  - criado `test/support/fixtures/agent_conversations_fixtures.ex` + registrado em
    `data_case.ex` e `conn_case.ex`; tabela de fixtures do `CLAUDE.md` atualizada
  - criado `test/blackboex/agent_conversations_test.exs` (49 tests)
  - editado `agent_conversations/AGENTS.md` (Public API + Fixtures), `apps/blackboex/AGENTS.md`
- **Design:** API parametrizada por `subject` (`%{type, id, organization_id,
  project_id}`). Espelha `FlowConversations` (lock `FOR UPDATE` + atribuição de
  sequence, TOCTOU recover no índice parcial, stats via `update_all(inc:)`) +
  extras da facade API (`update_run_metrics`/`touch_run`/`list_stale_runs`).
  Queries usam o subject (subject_type+subject_id). status do run = `:cancelled`
  (enum), evento de cancelamento = `:canceled`.
- **Verificação:** `make test` (SOZINHO, exit real 0, 3 execuções/seeds). `make
  lint` (SOZINHO, exit real 0: credo 0, dialyzer passed, prettier OK). agent tests
  isolados 49/0.
- **3 BUGS/FLAKES PRÉ-EXISTENTES consertados nesta fatia (ownership):**
  1. **Flake do CircuitBreaker (SISTÊMICO):** o `LLM.CircuitBreaker` é um GenServer
     GLOBAL (não-sandboxed). Quando um burst de testes que falham LLM cai na mesma
     janela de 60s, o breaker de :anthropic ABRE e testes de LLM não-relacionados
     falham com `:llm_circuit_open` (15 falhas: PageAgent.ContentPipeline +
     Docs.DocGenerator). Minhas ~49 tasks async perturbaram o ordering e
     dispararam. CAUSA-RAIZ pré-existente (não meu código — não faço chamada LLM;
     passam isolados). FIX SISTÊMICO: reset do breaker no `setup` do `DataCase`
     (`CircuitBreaker.reset(:anthropic)`) — testes de comportamento do breaker são
     `async:false`/`ExUnit.Case`, então rodam isolados e não correm com o reset.
     Generaliza o que o `session_test` já fazia por-arquivo. 2 execuções verdes
     consecutivas confirmam.
  2. **Flake timestamp-tie do DashboardQueries (mais 3 testes):** `api_metrics`,
     `overview_summary`, `llm_usage_series` project-scoped — mesma causa já
     consertada antes (get_default_project desempata só por segundo). Passam a usar
     o `project` do setup. (Já tinha consertado flow_metrics/llm_metrics em fatia
     anterior.)
  3. **Dialyzer no facade novo (15 warnings):** `get_active_conversation`/
     `list_recent_events_for_subject` estavam com spec de MAPA FECHADO
     (`%{type:, id:}`); passar o `subject()` de 4 chaves → incompatível (mapas de
     spec sem `optional(any())` são fechados no dialyzer) → cascata
     invalid_contract/no_return. FIX: tipo `subject_ref :: %{required(:type),
     required(:id), optional(any()) => any()}`; removido o destructure estreitante
     `%{type, id} = subject` da head do get_or_create; `conversation_attrs`
     destrutura `id` direto.
- **Aprendizados:**
  - **CircuitBreaker global = fonte recorrente de flake** em suíte async. Reset
    per-test no DataCase é a cura. (Esta era provavelmente a causa de vários
    "flakes transitórios" que vi em fatias anteriores!)
  - **Dialyzer + specs de mapa:** `%{a: t}` é mapa FECHADO; p/ aceitar supersets
    use `optional(any()) => any()`. Heads com destructure parcial de mapa podem
    estreitar o tipo inferido e quebrar specs.
  - **LiveResources Backpex admin para agent_* JÁ EXISTEM** (`BlackboexWeb.Admin.
    Agent{Conversation,Run,Event}Live`) — criados por trabalho paralelo; compilam
    contra meus schemas (warnings "redefining module" são de compilação paralela,
    benignos).
- **Próxima fatia (Fase 2, passo 5 — FECHA a Fase 2):** reescrever as 5 facades
  antigas (`Conversations`, `ProjectConversations`, `PageConversations`,
  `FlowConversations`, `PlaygroundConversations`) como SHIMS finos que delegam a
  `AgentConversations` com subject_type fixo, mantendo a assinatura pública atual
  (flow_id/page_id/etc. → subject map). Os testes da Fase 0 (facades antigas)
  devem continuar VERDES via shim. Mapear status `canceled`→`:cancelled` e os
  event_types específicos. Regra de ouro: as TABELAS antigas continuam (só Fase 5
  dropa); os shims passam a ESCREVER nas tabelas novas agent_*? NÃO — decisão de
  design a confirmar: shim deve escrever em agent_* (cutover de dados) OU continuar
  nas tabelas antigas? Reler plano §2 "Shims de compatibilidade" — diz "delegam
  para AgentConversations" (= escrevem nas agent_*). Pré-launch, sem dados, OK.
  CUIDADO: isso muda onde o runtime atual lê/escreve — validar testes de
  caracterização da Fase 0. Se ambíguo, PARAR e registrar blocked.

### 2026-06-07 — Fase 2 — schemas Ecto + CHECKs de enum — status: done
- **Fatia:** Fase 2, passo 2 (schemas + enum CHECK migration). Faltam: contexto
  facade `AgentConversations` + `AgentConversationQueries` (passo 3), fixtures
  `AgentConversationsFixtures` + named setups (passo 4), e os shims das 5 facades
  antigas (passo 5).
- **Arquivos:**
  - criado `lib/blackboex/agent_conversations/{agent_conversation,agent_run,agent_event}.ex`
  - criado `priv/repo/migrations/20260607060000_add_enum_check_constraints_to_agent_tables.exs`
  - criado `test/blackboex/agent_conversations/schemas_test.exs` (15 changeset puros)
  - editado `test/blackboex/agent_conversations/migration_test.exs` (+3 CHECK raw)
  - criado `lib/blackboex/agent_conversations/AGENTS.md` + registrado em
    `apps/blackboex/AGENTS.md` (context map) e `CLAUDE.md` (hierarquia)
- **Enum supersets levantados do código real (sem chute):** subject_type
  api/flow/page/playground/project; conv status active/archived; run status
  pending/running/completed/failed/cancelled/partial; run_type generation/edit/
  test_only/doc_only/generate/plan/execute; event_type = UNIÃO das 5 famílias
  (20 valores: ...tool_call/code_snapshot/plan_drafted/content_delta/
  definition_delta/code_delta/canceled...); role user/assistant/system/tool.
- **TDD:** changeset tests puros (sem insert → respeita fixtures adiadas +
  fixture-first) cobrindo Ecto.Enum válido/inválido, required, e `subject_id`
  nunca cast. DB CHECKs de run_type/event_type/role via SQL cru (extensão do
  migration_test). Verde: schemas_test 15/0, migration_test 10/0.
- **Verificação:** `make test` (SOZINHO, exit real 0). `make lint`: 1ª vez exit 2
  por **flake de compilação paralela** (`BlackboexWeb.Admin.VersionLive
  __phoenix_component_verify__/1 undefined` — código web-admin que NÃO toquei; o
  parallel checker do dialyzer pegou o módulo meio-compilado). Re-run SOZINHO →
  exit real 0 (credo 6710/0, dialyzer passed, prettier OK). Mudança é domain-only,
  não afeta compilação do web → flake confirmado.
- **Decisões/aprendizados:**
  - **`Blackboex.Schema` é wrapper de embedded_schema (DTO, `@primary_key false`)**
    — NÃO serve p/ schema de tabela. Apesar do CLAUDE.md dizer "use p/ TODOS os
    domain schemas", NENHUM schema de tabela o usa; todos usam `use Ecto.Schema` +
    `@primary_key {:id, :binary_id, autogenerate: true}` + `@foreign_key_type
    :binary_id`. Segui a REALIDADE do código (não o CLAUDE.md). Documentado no
    AGENTS.md novo.
  - **`subject_id` generated:** `field :subject_id, Ecto.UUID, read_after_writes:
    true` — fora do `cast`; teste afirma `refute Map.has_key?(cs.changes,
    :subject_id)`.
  - **Evento imutável:** `field :inserted_at, :utc_datetime_usec, autogenerate:
    {DateTime, :utc_now, []}` (igual flow_event), SEM `timestamps()`/updated_at.
  - **`user_id` em AgentRun:** `belongs_to :user, ..., type: :id` (bigint).
  - **run status padroniza `cancelled` (LL dobrado, grafia da API)**; event_type
    mantém `canceled` (L simples, grafia dos 4 outros p/ evento terminal). Shims
    farão o mapeamento na Fase 3.
  - **CHECK de subject_type dispensado:** `agent_conversations_subject_match` já
    rejeita qualquer valor fora dos 5.
  - **flake de `make lint` paralelo:** SEMPRE re-rodar sozinho antes de concluir;
    o parallel checker do dialyzer dá falso-negativo com módulos sendo recompilados.
- **Próxima fatia (Fase 2, passo 3):** contexto facade `Blackboex.AgentConversations`
  + `AgentConversationQueries` — união das funções das 5 facades, parametrizadas
  por subject (`%{type, id, organization_id, project_id}` ou struct). API mínima
  no plano §2.1 (get_or_create_active_conversation, start_new_conversation,
  archive_active_conversation, create_run, mark_run_running/complete_run/fail_run/
  cancel_run, append_event com lock+sequence, list_runs/list_events,
  thread_history, next_sequence, increment_conversation_stats). Usar
  `Blackboex.Tenancy` nos queries. TDD primeiro. Depois fixtures (passo 4) e shims
  (passo 5). Criar `AgentConversationsFixtures` quando for inserir em teste.

### 2026-06-07 — Fase 2 — migration agent_conversations/runs/events — status: done
- **Fatia:** Fase 2, passo 1 (migration). Início da Fase 2. Faltam: schemas Ecto
  (`AgentConversation`/`AgentRun`/`AgentEvent` com Ecto.Enum + CHECKs de
  run_type/event_type/role), contexto `AgentConversations` + `*Queries`, fixtures,
  e os shims das 5 facades antigas.
- **Arquivos:**
  - criado `apps/blackboex/priv/repo/migrations/20260607050000_create_agent_conversations.exs`
  - criado `apps/blackboex/test/blackboex/agent_conversations/migration_test.exs`
- **Regra de ouro respeitada:** só CRIA as 3 tabelas novas; nenhuma tabela antiga
  tocada.
- **TDD red→green REAL (demonstrado):** `mix test` auto-migra (alias `test:` roda
  `ecto.migrate --quiet`), então escrever a migration antes do 1º run mascarou o
  vermelho. Para provar não-vacuidade: `ecto.rollback` + mover o arquivo da
  migration p/ fora → `mix test` (auto-migrate sem nada pendente) → **7 tests, 7
  failures** ("relation agent_conversations does not exist"). Restaurei + migrei →
  **7 tests, 0 failures**.
- **O que o teste trava (via SQL cru, sem schema ainda):** generated column
  `subject_id` = COALESCE(api/flow/page/playground, project) [api→api_id,
  project→project_id]; CHECK `agent_conversations_subject_match` (rejeita 'api'
  sem api_id e 'project' com api_id); índice parcial único
  `agent_conversations_unique_active` (2ª ativa p/ mesmo subject falha; arquivar a
  1ª libera nova); índice único `agent_events_run_sequence_idx` (run_id, sequence).
- **Verificação:** `make test` (SOZINHO, exit real 0) → domain 2735/0, web passou.
  `make lint` (SOZINHO, exit real 0) → credo 0 issues, dialyzer passed, prettier OK.
  `IndexCoverageTest` → 0 failures (todas as FKs agent_* têm índice líder).
- **Decisões/aprendizados:**
  - **Convenção do repo > SQL literal do plano:** PK binary_id SEM default no banco
    (UUID app-side), `timestamps()`, colunas pontuais `:utc_datetime_usec`, eventos
    com `inserted_at :utc_datetime_usec default fragment("now()")` e SEM updated_at
    (imutável). NÃO usei `gen_random_uuid()` (o plano sugeria) p/ manter consistência;
    no teste cru gerei UUID com `Ecto.UUID.generate()` e timestamps com `now()`.
  - **Generated column via Ecto 3.13.5:** `add :subject_id, :binary_id, generated:
    "ALWAYS AS (COALESCE(...)) STORED"` — colunas referenciadas DEVEM ser
    declaradas ANTES no `create table`.
  - **FK composta de tenant** `(project_id, organization_id) → projects(id,
    organization_id)` nas 3 tabelas (reusa o índice único de Fase 1) — exige índice
    de suporte `(project_id, organization_id)` p/ o IndexCoverageTest. Subject FKs
    (api/flow/page/playground) tb precisam de índice cada (IndexCoverageTest).
  - **user_id = bigint** `references(:users, on_delete: :restrict)` (RESTRICT por
    §2.1; sem `type:` → default :id/bigint, igual às tabelas antigas).
  - **CHECKs de run_type/event_type/role ADIADOS** p/ a fatia de schemas (onde os
    Ecto.Enum definem as listas de valores; §2.1 SQL só traz subject_match +
    status). Esta migration traz: subject_match, conversations status_chk, runs
    status_chk.
  - **SQL cru + uuid no Postgrex:** params uuid precisam de `Ecto.UUID.dump!/1`
    (16 bytes); colunas uuid retornadas vêm binárias → `Ecto.UUID.load!/1` p/
    comparar com ids string das fixtures. user_id é bigint (int normal, sem dump).
- **Próxima fatia (Fase 2, passo 2):** schemas Ecto em
  `lib/blackboex/agent_conversations/` — `AgentConversation`, `AgentRun`,
  `AgentEvent` com `use Blackboex.Schema`, `Ecto.Enum` p/ subject_type/status/
  run_type/event_type/role, `subject_id` como `field :subject_id, Ecto.UUID,
  read_after_writes: true` (generated — fora do cast), changesets múltiplos, e
  CHECKs de run_type/event_type/role (migration adicional espelhando os Ecto.Enum;
  event_type é o SUPERSET das 5 famílias — levantar a lista real de cada família
  antes). TDD de schema/changeset primeiro. Criar `agent_conversations/AGENTS.md`
  e registrar na hierarquia raiz.

### 2026-06-07 — Fase 1 — helper `Blackboex.Tenancy` + PoC — status: done — ✅ FASE 1 COMPLETA
- **Fatia:** Fase 1, tarefa 4 (ÚLTIMA). Com isso a **Fase 1 está COMPLETA** (todas
  as 4 tarefas). `make ci` verde. Próxima fase: Fase 2 (modelo unificado
  agent_conversations/runs/events).
- **Arquivos:**
  - criado `apps/blackboex/lib/blackboex/tenancy.ex`
  - criado `apps/blackboex/test/blackboex/tenancy_test.exs`
  - editado `apps/blackboex/lib/blackboex/apis/api_queries.ex` (PoC)
  - editado `apps/blackboex/lib/blackboex/flows/flow_queries.ex` (PoC)
  - editado `apps/blackboex/AGENTS.md` (Invariants §7)
- **TDD red→green REAL:** teste do helper primeiro. RED: `UndefinedFunctionError
  Blackboex.Tenancy.scope_org/2` (módulo não existia) — 6 tests, 6 failures.
  Implementei `scope_org/2`/`scope_project/2` (aceitam `%Scope{}` OU id cru;
  **raise `ArgumentError` se o `%Scope{}` não tem o tenant** — evita query
  sem escopo / vazamento cross-tenant). GREEN: 6 tests, 0 failures.
- **Refactor PoC (sem mudança de comportamento):** `ApiQueries` e `FlowQueries`
  passam a compor `Tenancy.scope_org/2`/`scope_project/2` no lugar de
  `where([x], x.organization_id == ^id)`. Testes de facade verdes:
  tenancy+apis+flows = 110 tests, 0 failures.
- **Verificação:** `make ci` (exit real 0) → ✓ Credo, ✓ Tests, ✓ Dialyzer →
  "All checks passed!". (fechamento de fase usa `make ci`.)
- **Aprendizados/surpresas:**
  - **Binding posicional do Ecto:** `Tenancy.scope_org(q, id)` faz
    `where(q, [r], ...)`; encadear depois `order_by([a], ...)` funciona porque o
    binding é POSICIONAL (1ª source), o alias (`r` vs `a`) é irrelevante.
  - **`Scope` carrega structs completos** (`organization: %Organization{}`,
    `project: %Project{}`), não ids soltos — por isso o match
    `%Scope{organization: %{id: org_id}}`.
  - **Helper de módulo único ≠ AGENTS.md de diretório:** `Tenancy` é um módulo
    top-level (não um contexto/dir), então documentei no mapa de contexto do
    domínio (`apps/blackboex/AGENTS.md` Invariants) em vez de criar um AGENTS.md
    novo. `@moduledoc` rico no próprio módulo.
  - **`make ci` existe e é o gate de fechamento de fase** (`scripts/ci.exs`:
    compile+format+credo+tests+dialyzer+js). Rodou verde de primeira desta vez.
- **Próxima fatia (FASE 2 — modelo unificado de conversas):** começar pela
  migration criando `agent_conversations`/`agent_runs`/`agent_events` exatamente
  como §2.1 do plano (generated column `subject_id`, CHECKs de subject, índices
  parciais — "1 ativa por subject", `(run_id, sequence)` único). NÃO dropar nada
  (regra de ouro). Validar generated column + CHECK com teste de schema cedo
  (`read_after_writes: true` no `subject_id`). Reler §2.1 do plano com atenção
  antes de escrever a migration. Depois: schemas, contexto `AgentConversations`,
  fixtures, e os shims das 5 facades antigas.

### 2026-06-07 — Fase 1 — CHECK de enum em flows/pages/plans/plan_tasks — status: done
- **Fatia:** Fase 1, tarefa 3 (conclusão). Com isso a tarefa 3 está COMPLETA
  (apis + flows + pages + plans + plan_tasks). Falta só a tarefa 4 (helper
  `Blackboex.Tenancy`) para FECHAR a Fase 1.
- **Arquivos:**
  - editado `apps/blackboex/test/blackboex/tenancy/enum_check_constraints_test.exs` (+6 testes)
  - criado `apps/blackboex/priv/repo/migrations/20260607040000_add_enum_check_constraints_to_flows_pages_plans.exs`
  - editado `flows/AGENTS.md`, `pages/AGENTS.md`, `plans/AGENTS.md`
- **TDD red→green REAL:** 6 testes (`change/2` com valor inválido) p/ `flows.status`,
  `pages.status`, `plans.status`, `plan_tasks.{status,artifact_type,action}`.
  RED: 12 tests, 6 failures (writes sucediam). Migration cria 6 CHECKs espelhando
  os `@valid_*`. GREEN: 12 tests, 0 failures (`Ecto.ConstraintError{type: :check}`).
- **Valores (confirmados nos schemas):** flows.status=draft/active/archived;
  pages.status=draft/published; plans.status=draft/approved/running/done/partial/failed;
  plan_tasks.status=pending/running/done/failed/skipped;
  plan_tasks.artifact_type=api/flow/page/playground; plan_tasks.action=create/edit.
  `playgrounds` NÃO tem campo status (nada a constrainir).
- **Verificação:** `make test` (SOZINHO, exit real 0). `make lint` (SOZINHO, exit
  real 0 — credo 6674/0, dialyzer passed, prettier OK). Os enum tests rodam em
  12 tests/0 failures isolados.
- **Aprendizados/surpresas:**
  - **`make test`/`make lint` deram exit transitório ≠ 0 e depois 0** sem mudança
    minha (mesmo padrão flake já visto). SEMPRE capturar o exit real
    (`> log 2>&1; ec=$?`) e re-rodar SOZINHO antes de concluir; minha mudança é
    determinística (CHECK falha sempre). NÃO concluir baseado num único run.
  - **CWD persiste entre chamadas Bash** e me ferrou: rodei `mix format
    apps/blackboex/...` de dentro de `apps/blackboex` → paths errados → chain
    abortou antes do `make test` (log vazio). Rodar format/check/make SEMPRE com
    `cd /Users/rodrigo/src/blackboex &&` explícito (ou `mix format` sem paths da raiz).
  - **rtk trunca os logs capturados** de `make test`/`make lint` (resumos por app
    somem). Confiar no EXIT real capturado, não no grep do log truncado.
- **Próxima fatia:** Fase 1, tarefa 4 (FECHA a Fase 1) — helper `Blackboex.Tenancy`
  com `scope_org(query, scope_or_org_id)` e `scope_project(query, scope_or_project_id)`
  (ver skill ecto-thinking: prepare_query/raise se faltar tenant). TDD: teste do
  helper + refatorar 2-3 `*Queries` como prova de conceito (ex.: `ApiQueries`),
  garantindo que os testes de query existentes seguem verdes. Criar
  `lib/blackboex/tenancy.ex` + `@spec` + AGENTS.md. Ao fechar a fase, rodar
  `make ci` e marcar Fase 1 como done no §8 do plano e em "Estado das fases".

### 2026-06-07 — Fase 1 — CHECK constraints de enum em `apis` — status: done
- **Fatia:** Fase 1, tarefa 3, APENAS `apis` (4 campos enum). Faltam os demais
  campos/tabelas (`flows.status`, `plans.status`, etc.) e a tarefa 4 (helper
  `Blackboex.Tenancy`) para fechar a Fase 1.
- **Arquivos:**
  - criado `apps/blackboex/test/blackboex/tenancy/enum_check_constraints_test.exs`
  - criado `apps/blackboex/priv/repo/migrations/20260607030000_add_enum_check_constraints_to_apis.exs`
  - editado `apps/blackboex/lib/blackboex/apis/AGENTS.md` (invariante #11)
- **TDD red→green REAL:** 4 testes que, partindo de fixture válida, usam
  `Ecto.Changeset.change/2` (sem validações) p/ gravar valor inválido em
  status/method/template_type/visibility. RED: os updates SUCEDIAM (5 tests, 4
  failures) — sem CHECK no banco. Migration cria 4 CHECKs (`apis_status_check`
  etc.) espelhando os `@valid_*` da `Api`. GREEN: levanta
  `Ecto.ConstraintError{type: :check, constraint: "apis_<campo>_check"}`.
- **Verificação:** `make test` (SOZINHO) → domain 2715/0, web 1155/0, combinado
  exit 0. `make lint` (SOZINHO, exit real 0) → credo 6674 mods/funs 0 issues,
  dialyzer passed, format/prettier OK.
- **Aprendizados/surpresas:**
  - **CHECK violation vira `Ecto.ConstraintError{type: :check}`** (igual ao FK):
    o Ecto reconhece o nome da constraint e levanta ConstraintError mesmo sem
    `check_constraint/3` declarado no changeset. `validate_inclusion/3` já cobre o
    caminho de changeset; o CHECK é só backstop p/ writes crus (admin/eval), então
    NÃO precisei adicionar `check_constraint` aos changesets.
  - **`col IN (...)` deixa NULL passar** (CHECK só falha em FALSE) — ok pois as
    colunas são `null:false` com default.
  - **FLAKE observado (NÃO reproduzido, NÃO meu):** a 1ª execução combinada de
    `make test` saiu exit 1 com a suíte WEB; domain e web passam SOZINHOS
    (2715/0 e 1155/0) e a re-execução combinada ficou verde. Minha mudança é
    determinística (CHECK falharia sempre, não intermitente). O output da web foi
    truncado pelo rtk e não consegui identificar o teste; registrado p/ atenção
    futura (possível flake de timing/async na suíte web), sem alegar correção.
  - **`mix format` PRECISA rodar da RAIZ do umbrella** (de novo): rodei do dir
    errado e o `format.check` do `make lint` pegou a migration não-formatada
    (constraint curta de `visibility` deve colapsar p/ 1 linha). Sempre formatar
    da raiz e confirmar com `mix format --check-formatted` antes do `make lint`.
- **Próxima fatia:** Fase 1, tarefa 3 (continuação) — CHECK constraints de enum nas
  demais tabelas/campos que permanecem: `flows.status` (ver `@valid_statuses` em
  `flows/flow.ex`), `plans.status` (+ `plan_tasks.status`?), `playgrounds`/`pages`
  status, `memberships.role`/`organizations.plan` (esses já são `Ecto.Enum`? —
  conferir, podem já ter CHECK ou não precisar). Mesmo padrão TDD. Depois: tarefa 4
  (`Blackboex.Tenancy` helper `scope_org/2`/`scope_project/2` + refatorar 2-3
  `*Queries` como prova de conceito).

### 2026-06-07 — Fase 1 — FK composta de tenant em flows/pages/playgrounds — status: done
- **Fatia:** Fase 1, tarefa 2 (conclusão) — FK composta de tenant nas 3 tabelas
  restantes. Com isso a tarefa 2 está COMPLETA (apis + flows + pages +
  playgrounds). Faltam tarefa 3 (check constraints de enum) e tarefa 4 (helper
  `Blackboex.Tenancy`) para fechar a Fase 1.
- **Arquivos:**
  - editado `apps/blackboex/test/blackboex/tenancy/composite_tenant_fk_test.exs` (+3 describes: flows/pages/playgrounds)
  - criado `apps/blackboex/priv/repo/migrations/20260607020000_add_composite_tenant_fk_to_flows_pages_playgrounds.exs`
  - editado `flows/flow.ex`, `pages/page.ex`, `playgrounds/playground.ex` (`foreign_key_constraint(:project_id)`)
  - editado `flows/AGENTS.md` (Key Invariants), `pages/AGENTS.md` + `playgrounds/AGENTS.md` (Key Patterns)
- **TDD red→green REAL:** 3 testes inserindo via `<Schema>.changeset` com
  `organization_id` ≠ org do project. RED: os 3 inserts SUCEDIAM (6 tests, 3
  failures). Migration: loop nas 3 tabelas — drop FK plano, recria composta
  `(project_id, organization_id) → projects(id, organization_id)` (`with:`,
  `match: :full`, mantém `on_delete: :delete_all`), cria índice de suporte
  `(project_id, organization_id)`. `foreign_key_constraint(:project_id)` nos 3
  changesets. GREEN: 7 tests (6 FK + IndexCoverage), 0 failures.
- **Verificação:** `make test` (SOZINHO, exit real 0) → **2710 tests, 0 failures**.
  `make lint` (SOZINHO, exit real 0) → credo 6672 mods/funs 0 issues, dialyzer
  passed (10 skipped via ignore), format/prettier OK.
- **Aprendizados/surpresas:**
  - As 3 tabelas já eram idênticas à apis no FK de project_id (`:delete_all`,
    `null:false`) e todas têm `organization_id` (`null:false`). O índice único
    `projects (id, organization_id)` (criado na fatia de apis) foi reusado.
  - **`projects` é o alvo compartilhado:** uma vez criado o índice único
    `(id, organization_id)`, todas as FKs compostas o reusam — não recriar.
  - **`IndexCoverageTest` de novo:** cada FK composta exigiu seu índice
    `(project_id, organization_id)` (os `(project_id, slug|inserted_at|name)`
    existentes não satisfazem o "leading exatamente = colunas da FK"). Migration
    em loop nas 3 tabelas, simples e DRY.
  - Os 3 schemas auto-geram slug e exigem org_id/user_id (page/playground) ou só
    name+project_id (flow); todos têm `organization_id` no cast — `foreign_key_constraint`
    converte a violação composta em `{:error, changeset}` com erro em `:project_id`.
- **Próxima fatia:** Fase 1, tarefa 3 — check constraints de enum no banco para as
  tabelas que permanecem: `apis.status/method/template_type/visibility`,
  `flows.status`, `plans.status`, etc. (campos hoje `:string` + `validate_inclusion`
  sem CHECK). Migration `create constraint(...)`; TDD: insert cru via `Repo` com
  valor inválido deve violar a constraint. Conferir os valores válidos reais em
  cada schema (`@valid_*`) antes de escrever os CHECKs. Depois: tarefa 4
  (`Blackboex.Tenancy` helper `scope_org/2`/`scope_project/2`).

### 2026-06-07 — Fase 1 — FK composta de tenant em `apis` — status: done
- **Fatia:** Fase 1, tarefa 2, APENAS `apis` (a canônica, tem `move_*`). Faltam
  flows/pages/playgrounds (mesma FK composta), tarefa 3 (check constraints de
  enum) e tarefa 4 (helper `Blackboex.Tenancy`).
- **Arquivos:**
  - criado `apps/blackboex/test/blackboex/tenancy/composite_tenant_fk_test.exs`
  - criado `apps/blackboex/priv/repo/migrations/20260607010000_add_composite_tenant_fk_to_apis.exs`
  - editado `apps/blackboex/lib/blackboex/apis/api.ex` (`foreign_key_constraint(:project_id)`)
  - editado `apps/blackboex/lib/blackboex/apis/AGENTS.md` (invariante #10)
  - editado `apps/blackboex/test/blackboex/apis/dashboard_queries_test.exs` (fix de flake pré-existente — ver abaixo)
- **TDD red→green REAL:** insert via `Api.changeset` com `organization_id` ≠ org do
  project. RED: insert SUCEDIA (`{:ok, %Api{}}`) — sem constraint ligando org↔project.
  Migration: índice único `projects (id, organization_id)` (alvo da FK) + recria
  `apis.project_id` como FK composta `(project_id, organization_id) →
  projects(id, organization_id)` (`with:`, `match: :full`) + índice de suporte
  `apis (project_id, organization_id)`. `foreign_key_constraint(:project_id)` no
  changeset. GREEN: `{:error, changeset}` com erro em `:project_id`.
- **Verificação:** `mix test ...composite_tenant_fk_test.exs ...user_fk... ...index_coverage...`
  → 6 tests, 0 failures. `make test` (SOZINHO) → **2707 tests, 0 failures**.
  `make lint` (SOZINHO, exit real 0) → limpo (dialyzer 10 skipped via ignore,
  credo/format/eslint/prettier OK).
- **Aprendizados/surpresas:**
  - **Já existia guard de app `Apis.ensure_project_in_org/2`** (usado por
    `create_api`/`move_api`). A FK composta é o BACKSTOP de banco p/ inserts crus
    (admin/eval) que driblam a facade — exatamente a preocupação do §1.4.2. Por
    isso o teste insere via `Api.changeset` direto (não pela facade, que barraria
    antes com `{:error, :forbidden}`).
  - **`IndexCoverageTest` exige índice líder cobrindo TODA FK.** A FK composta
    `(project_id, organization_id)` precisou de `create index(:apis, [:project_id,
    :organization_id])` — o índice `(project_id)`/`(project_id, slug)` existente
    não satisfaz. Rodar essa suíte é obrigatório ao mexer em FK.
  - **Re-aplicar migration já aplicada:** após editar a migration p/ adicionar o
    índice, usei `MIX_ENV=test mix ecto.reset` (recria do zero) — `ecto.rollback`
    falharia pois o `down` novo dropa um índice que não existia na versão aplicada.
  - **FLAKE pré-existente consertado (ownership):** `DashboardQueriesTest`
    "excludes executions from other projects" deu vermelho INTERMITENTE na suíte
    cheia (passa isolado; verde em re-run). Causa-raiz: `Projects.get_default_project/1`
    desempata só por `inserted_at` (precisão de SEGUNDO); quando o projeto do setup
    e o `other_project` nascem no mesmo segundo, o "default" vira não-determinístico
    e os dois flows caem no mesmo project → `total_flows == 2`. NÃO é causado pela
    minha mudança (apis FK não afeta contagem de flows; minha mudança é apis-only;
    re-run com a mudança no lugar ficou verde). Consertei de forma determinística:
    o `setup` agora captura/retorna o `project` (quando é o único) e os 2 testes
    project-scoped (flow + llm) usam-no explicitamente em vez de `get_default_project`
    após criar um 2º project.
  - **NÃO confiar em `exit 0` de pipeline `make x | tail; echo`:** o `echo`/`tail`
    mascaram o status do `make`. Capturar com `> log 2>&1; echo $? > exit` OU
    `set -o pipefail` + `${PIPESTATUS[0]}` sem comando posterior.
- **Próxima fatia:** Fase 1, tarefa 2 (continuação) — FK composta de tenant em
  `flows`, `pages`, `playgrounds` (reusa o índice único `projects (id,
  organization_id)`, já criado; cada uma: drop FK plano de project_id, recria
  composto `with: [organization_id: :organization_id], match: :full`, mantém
  `on_delete` atual, adiciona índice de suporte `(project_id, organization_id)`,
  e `foreign_key_constraint(:project_id)` no changeset). TDD igual. Conferir
  `on_delete` atual de cada (apis era `:delete_all`). Depois: tarefa 3 (check
  constraints de enum) e tarefa 4 (`Blackboex.Tenancy`).

### 2026-06-07 — Fase 1 — on_delete fix (runs + playground_runs) — status: done
- **Fatia:** Fase 1, tarefa 1 (corrigir bug `on_delete` `:nilify_all`+`null:false`).
  Fase 1 NÃO está completa — faltam FK composta de tenant, check constraints de
  enum e helper `Blackboex.Tenancy`.
- **Arquivos:**
  - criado `apps/blackboex/test/blackboex/tenancy/user_fk_on_delete_test.exs`
  - criado `apps/blackboex/priv/repo/migrations/20260607000000_fix_runs_and_playground_runs_user_fk.exs`
  - editado `apps/blackboex/lib/blackboex/conversations/AGENTS.md` (gotcha #8)
  - editado `apps/blackboex/lib/blackboex/playground_conversations/AGENTS.md` (§Database)
- **TDD red→green REAL:**
  - RED: teste afirma que deletar user com runs levanta FK violation; estado atual
    levantava `Postgrex.Error{code: :not_null_violation}` (o `UPDATE ... SET
    user_id = NULL` do `:nilify_all`) → falha pelo motivo certo. Evidência colada
    no histórico (relation "playground_runs", pg_code 23502).
  - Migration: `drop constraint *_user_id_fkey` + `modify :user_id,
    references(:users, on_delete: :nothing), null: false` para `runs` e
    `playground_runs` (espelha `fix_page_runs_user_fk.exs`). `down` simétrico.
  - GREEN: pós-fix levanta `Ecto.ConstraintError{type: :foreign_key, constraint:
    "runs_user_id_fkey" / "playground_runs_user_id_fkey"}`.
- **Verificação:** `mix test ...user_fk_on_delete_test.exs` → 2 tests, 0 failures.
  `make test` (rodado SOZINHO) → **2704 tests, 0 failures (61 excluded)**.
  `make lint` → exit 0 (format + credo strict + dialyzer + eslint + prettier).
- **Aprendizados/surpresas:**
  - **Ecto.ConstraintError vs Postgrex.Error:** `Repo.delete(struct)` sem
    changeset constraint levanta `Ecto.ConstraintError` quando o Ecto reconhece a
    FK (delete bloqueado por RESTRICT) — mas levanta `Postgrex.Error` cru para
    violação NOT NULL (o caso `:nilify_all`). Por isso a assertion final é
    `Ecto.ConstraintError{type: :foreign_key}`, não `Postgrex.Error`.
  - **Isolar a FK no teste:** user dono de org tem MUITAS linhas referenciando-o
    (memberships, projects, apis...). Usei um `actor = user_fixture()` separado
    cujo ÚNICO vínculo é o run, para que a violação seja inequivocamente a FK do
    run. Playground: passar `:conversation` (de outro owner) + `:user` (actor) ao
    `playground_run_fixture` isola a FK de `playground_runs`.
  - **NUNCA rodar `make test` e `make lint` em paralelo:** dialyzer satura CPU e
    um `assert_receive ..., 1000` (StreamHandlerTest) deu flake. Sozinho passa.
    Rodar gates pesados em série.
  - **Migrar test DB manualmente** após criar migration: `MIX_ENV=test mix
    ecto.migrate` (o `mix test` não migra sozinho). DEV db precisa de
    `make db.reset`/migrate antes de rodar a app — irrelevante p/ os testes.
- **Próxima fatia:** Fase 1, tarefa 2 — FK composta de tenant em
  `apis/flows/pages/playgrounds` (`references(:projects, with: [organization_id:
  :organization_id], match: :full)`), exigindo índice único `projects (id,
  organization_id)`. TDD: insert/changeset com `organization_id` divergente do
  `project.organization_id` deve falhar com `foreign_key_constraint`; ajustar
  `Api.move_project_changeset` p/ setar `organization_id` coerente. Regra de ouro:
  não remover caminho antigo.

### 2026-06-07 — Fase 0 — e2e do API agent + CLOSURE da Fase 0 — status: done
- **Modo:** ralph (PRD em `.omc/prd.json` — "Agent Unification — Fase 0 closure").
- **Arquivos:**
  - criado `apps/blackboex/test/blackboex/agent_integration_test.exs`
  - editado `apps/blackboex/lib/blackboex/agent/AGENTS.md` (nova seção `## Tests`)
  - editado `docs/plans/agent-and-data-model-unification.md` (§8: Fase 0 = [x])
  - editado este log (Estado das fases: Fase 0 = [x])
- **US-001 — teste e2e do API agent:** caracteriza o caminho público
  `Agent.start_generation/3 → Oban.drain_queue(:generation) → Agent.Session →
  broadcast terminal + estado persistido`. Determinístico via stub
  block-then-release + contador compartilhado (1ª chamada LLM bloqueia até
  `:release`, devolve `{:error}`; chamadas seguintes erram na hora → sem hang,
  sem corrida na subscrição do tópico de run). Caminho de FALHA escolhido de
  propósito: o `CodePipeline` real (plan→generate→format→compile→test) não é
  stubbável a sucesso de forma determinística. Sucesso+ApiVersion já está
  travado por `Agent.SessionTest` (via injeção `fake_ref`).
- **US-002 — closure:** confirmados os 5 e2e por agente: api
  (`agent_integration_test.exs`, novo), flow (`flow_agent_integration_test.exs`),
  page (`page_agent_integration_test.exs`), playground
  (`playground_agent_integration_test.exs`), project
  (`integration/project_agent_e2e_test.exs`). Fase 0 marcada done no plano §8 e
  aqui.
- **Teste primeiro (caracterização):** passou de primeira (esperado p/ teste de
  caracterização). Significância: depende do stub do LLM e exercita todo o
  pipeline real a partir do entrypoint público + Oban.
- **Verificação:** `mix test ...agent_integration_test.exs --include integration`
  rodado 2× (seeds 1000/2000) → 1 test, 0 failures cada (não-flaky).
  `mix format --check-formatted` + `mix credo --strict` no arquivo novo → limpos.
  `make test`/`make lint`/`make ci` finais: ver bloco de verificação do ralph.
- **Aprendizados/surpresas:**
  - **API agent já era o mais coberto dos 5** (`Agent.SessionTest` ~1900 linhas,
    `:integration`, cobre sucesso→ApiVersion+source upsert+schema registration,
    partial, falha, timeout, circuit breaker, stats, edit→proposal). A lacuna era
    só o **driver público→Oban→terminal**, padrão que os outros 4 já tinham.
  - **API broadcasts só no tópico de run** (`Session.broadcast/2` → `run:#{id}`);
    `:agent_run_started` vai no tópico `api:#{id}` (pelo KickoffWorker). Como
    `start_generation/3` devolve o `api.id` (não o `run_id`), há corrida para
    subscrever o tópico de run → resolvida com block-then-release.
  - **Vocabulário PubSub do API** (p/ unificar na Fase 3):
    `{:agent_run_started, %{run_id, run_type}}` (api topic),
    `{:agent_started/:agent_action/:agent_completed/:agent_failed, ...}` (run topic).
  - **Fila Oban do API = `:generation`** (não `:agent`); worker
    `Blackboex.Agent.KickoffWorker`, `unique: [keys: [:api_id, :run_type], period: 30]`,
    timeout 7 min, max_attempts 5.
- **Próxima fatia (Fase 1 — tenancy/integridade, nova run de ralph/loop):**
  começar pelo bug de `on_delete`: migration trocando `runs` e `playground_runs`
  de `:nilify_all`+`null:false` para `references(:users, on_delete: :nothing)`,
  `null: false`. TDD: teste que cria user+run e tenta `Repo.delete(user)` →
  deve ser bloqueado (RESTRICT) com erro claro. Depois: FK composta de tenant
  (`apis/flows/pages/playgrounds`), check constraints de enum, helper
  `Blackboex.Tenancy`. Respeitar regra de ouro (não remover caminho antigo).

### 2026-06-07 — Fase 0 — e2e characterization test do Flow agent — status: done
- **Arquivos:**
  - criado `apps/blackboex/test/blackboex/flow_agent_integration_test.exs`
  - editado `apps/blackboex/lib/blackboex/flow_agent/AGENTS.md` (seção Tests)
  - criado este log + template
- **Teste primeiro (caracterização):** novo teste e2e `start → KickoffWorker →
  Session → ChainRunner → flow.definition updated`. Por ser caracterização de
  comportamento existente, passou de primeira (esperado). Significância vem de
  exercitar o pipeline real + depender do stub do LLM.
- **Implementação:** nenhuma mudança de produção (só rede de segurança). Espelhei
  `page_agent_integration_test.exs` adaptando ao runtime do Flow (tópico
  `flow_agent:flow:#{id}`, `kind: :edit`, `Flows.record_ai_edit`, `@minimal_flow`).
- **Verificação:** `mix test test/blackboex/flow_agent_integration_test.exs --include integration`
  → 1 test, 0 failures. `make test` → **2701 tests, 0 failures (61 excluded)**.
  `mix format --check-formatted` + `mix credo --strict` no arquivo novo → limpos.
- **Documentação atualizada:** `flow_agent/AGENTS.md` Tests section.
- **Aprendizados/surpresas:** ver "Aprendizados acumulados" acima — destaque:
  o baseline do plano para Fase 0 está desatualizado (facade tests + fixtures de
  Flow/Playground JÁ EXISTEM e são abrangentes). Lacuna real da Fase 0 = testes
  e2e de caracterização do **runtime** dos agentes API e Flow (os únicos sem
  `*_integration_test.exs`; Page/Playground/Project já têm). Flow agora coberto.
- **Próxima fatia:** Fase 0 — e2e characterization test do **API agent**
  (`agent_test.exs` hoje só tem `:unit` de validação/enqueue). Mirar
  `page_agent_integration_test.exs`/este; cuidado: API é multi-arquivo + tool
  calls + timeout 7min + artefato `ApiFile`+`ApiVersion`. Verificar fila Oban
  (`:agent`?), tópicos (`run:#{id}`/`api:#{id}`), e como o resultado é aplicado
  (`code_pipeline.ex`). Depois disso, Fase 0 fica completa → reavaliar Fase 1.
