# Plano: Unificação do Agente de IA + Modelagem de Conversas + Tenancy

> **Status:** proposto / não iniciado
> **Autor original:** análise de arquitetura (pré-launch)
> **Pré-requisito de leitura:** este documento + `CLAUDE.md` (raiz) + os `AGENTS.md` das áreas tocadas.
> **Idioma:** o plano está em inglês por consistência com o restante da documentação técnica do repo. As decisões e o racional estão explicados de forma autocontida.

---

## 0. Como usar este documento (para agentes executores sem contexto prévio)

Você é um agente de IA que vai executar **uma fatia** deste plano. Antes de escrever qualquer código:

1. **Leia o `CLAUDE.md` na raiz.** As regras dele têm precedência sobre tudo. Pontos que vão te pegar:
   - **TDD é obrigatório.** Escreva o teste primeiro, veja falhar pelo motivo certo, então implemente o mínimo. Sem exceção.
   - **Nunca faça commit** sem o usuário pedir explicitamente.
   - **`make test` + `make lint` depois de cada mudança.** Conserte TODOS os problemas, inclusive pré-existentes. Zero warnings (Credo `[D]` e Dialyzer inclusos).
   - **Fixture-first:** todo schema inserido em teste usa função de fixture. Schema novo → fixture nova ANTES dos testes. Atualize a tabela de fixtures no `CLAUDE.md`.
   - **Documentação é parte da tarefa:** módulo/função/contexto novo → atualize o `AGENTS.md` da área. A tarefa não está "done" sem isso.
   - **`@spec` em toda função pública.** LiveViews finas, delegam para contextos. Facade + `*Queries` + sub-contextos quando passar de 300 linhas.
   - **Mudanças em servidor só via Ansible** — irrelevante aqui (mudança é de código), mas não tente deployar.
2. **Não confie em documentação gerada por agentes.** Releia o código-fonte real dos módulos que vai tocar. Este plano cita caminhos e assinaturas; confirme-os antes de assumir.
3. **Trabalhe em fatias verificáveis.** Cada fase abaixo tem: objetivo, arquivos, passos TDD, critérios de aceite e comandos de verificação. Não avance de fase com teste vermelho ou lint sujo.
4. **Projeto é pré-launch.** Não há dados em produção. Migrations destrutivas são permitidas e preferíveis a migrations de dados complexas. Ao final, faremos squash das migrations.

---

## 1. Contexto: o que existe hoje (estado verificado)

### 1.1 Cinco "famílias de conversa" duplicadas

Existem **5 triplas quase idênticas** `conversation → run → event`, uma por tipo de agente:

| Família | Contexto (facade) | Schemas / tabelas | Subject |
|---|---|---|---|
| API code-gen | `Blackboex.Conversations` | `conversations` / `runs` / `events` | `apis` |
| Project (planner) | `Blackboex.ProjectConversations` | `project_conversations` / `project_runs` / `project_events` | `projects` |
| Page | `Blackboex.PageConversations` | `page_conversations` / `page_runs` / `page_events` | `pages` |
| Flow | `Blackboex.FlowConversations` | `flow_conversations` / `flow_runs` / `flow_events` | `flows` |
| Playground | `Blackboex.PlaygroundConversations` | `playground_conversations` / `playground_runs` / `playground_events` | `playgrounds` |

São **15 tabelas + 15 schemas + 5 facades + 5 `*Queries`** para um único conceito. As facades têm ~17 funções idênticas em forma (`get_or_create_*`, `create_run`, `append_event`, `complete_run`, `fail_run`, `cancel_run`, `list_runs`, `list_events`, `next_sequence`, `increment_conversation_stats`, `thread_history`, ...). A manutenção de contadores é idêntica em todas: `Repo.update_all(inc: increments)`.

**Já divergiram** (prova de que cópia manual apodrece):
- `conversations` (API) **não tem** `project_id` nem `archived_at`; as outras 4 têm.
- `events` (API) é rico: `tool_name/tool_input/tool_output/tool_success/tool_duration_ms/code_snapshot/test_snapshot/role` + tokens por evento. Os outros `*_events` só têm `event_type/content/metadata`.
- `runs` (API) tem `final_code/final_test_code/final_doc/config/model/fallback_model/api_version_id`; `flow_runs` tem `definition_before/after`; `page_runs`/`playground_runs` têm `content_before/after` / `code_before/after`; `project_runs` não tem payload.
- **Cobertura de teste desigual:** `flow_conversations` e `playground_conversations` **não têm NENHUM teste**. As demais têm só testes de schema.

### 1.2 Cinco runtimes de agente duplicados

Cada agente é um orquestrador escrito à mão, **sem nenhuma abstração compartilhada** (sem behaviour, sem protocol, sem módulo-base). Estrutura por agente:

```
<agent>.ex                      # facade público: start_generation/start_edit/start
<agent>/kickoff_worker.ex       # Oban: get-or-create conversation, cria run, evento seq 0, broadcast, inicia Session
<agent>/session.ex              # GenServer: circuit breaker, Task.async_nolink, timeout, lifecycle
<agent>/chain_runner.ex         # success/failure handlers: append event, completa run, aplica artefato, broadcast
<agent>/stream_manager.ex       # buffering de tokens + broadcast de deltas
<agent>/<x>_pipeline.ex         # chamada de LLM específica
<agent>/prompts*.ex             # prompts específicos
```

Mapeamento confirmado (caminhos reais sob `apps/blackboex/lib/blackboex/`):

| Agente | Facade | Entry points | Session timeout | Pipeline | Artefato produzido |
|---|---|---|---|---|---|
| API | `agent.ex` (`Blackboex.Agent`) | `start_generation/3`, `start_edit/3` | 7 min | `agent/code_pipeline.ex` | `ApiFile` + `ApiVersion` (multi-arquivo) |
| Flow | `flow_agent.ex` | `start/3` | 3 min | `flow_agent/definition_pipeline.ex` | `Flow.definition` (JSON) |
| Page | `page_agent.ex` | `start/3` | 3 min | `page_agent/content_pipeline.ex` | `Page.content` (markdown) |
| Playground | `playground_agent.ex` | `start/3` | 3 min | `playground_agent/code_pipeline.ex` | `Playground.code` (snippet) |
| Project | `project_agent.ex` | `start_planning/3`, `start_continuation/3` | — (Planner síncrono) | `project_agent/planner.ex` | `Plan` + `PlanTask[]` |

O **Project Agent** é meta-orquestrador: `planner.ex` gera o plano; `plan_runner_worker.ex` despacha cada `PlanTask` para o KickoffWorker do agente-filho certo (api/flow/page/playground), passando um `run_id` pré-gerado; `broadcast_adapter.ex` normaliza os eventos terminais dos 4 agentes-filhos (que hoje têm vocabulários de PubSub diferentes); `recovery_worker.ex` faz polling de runs travados.

**Vocabulário de PubSub diverge por agente** (precisa ser unificado):

| Agente | Tópico de run | Mensagens |
|---|---|---|
| API | `run:#{run_id}` / `api:#{api_id}` | `:agent_started/:agent_streaming/:agent_completed/:agent_failed` |
| Flow | `flow_agent:run:#{run_id}` / `flow_agent:flow:#{flow_id}` | `:definition_delta/:run_completed/:run_failed` |
| Page | `page_agent:#{org_id}:page:#{page_id}` / `page_agent:run:#{run_id}` | `:content_delta/:run_completed/:run_failed` |
| Playground | `playground_agent:playground:#{id}` / `playground_agent:run:#{run_id}` | `:code_delta/:run_completed/:run_failed` |
| Project | `project_plan:#{plan_id}` / `project_plan:project:#{project_id}` | `:plan_drafted/:plan_status_changed/...` |

### 1.3 Cinco LiveViews de chat duplicadas

~4.000 linhas de loop de chat escritas à mão:
- `live/api_live/edit/chat_live.ex`
- `live/page_live/edit.ex`
- `live/playground_live/edit.ex`
- `live/project_agent_live/index.ex`
- `live/flow_live/edit.ex`

Cada uma assina tópicos diferentes, acumula eventos em assigns (sem `Phoenix.LiveView.stream`, exceto Project que recarrega do banco) e renderiza um `*ChatPanel` próprio. Existe um shell compartilhado `components/editor/agent_chat_panel.ex`, mas o render de eventos é hand-coded por agente.

### 1.4 Problemas de tenancy / modelagem (independentes da duplicação)

1. **Bug de `on_delete` latente.** A migration `20260422150000_fix_page_runs_user_fk.exs` documenta que `on_delete: :nilify_all` + `null: false` são incompatíveis (deletar user faz rollback). Foi corrigido para `:nothing` em `page_runs`/`flow_runs`/`project_runs`, mas **`runs` (API) e `playground_runs` ainda têm `:nilify_all` + `null: false`** — bug presente.
2. **Denormalização de tenant sem garantia.** Quase toda tabela carrega `organization_id` + `project_id`, mas `project` já tem `organization_id`. Não há FK composta garantindo `recurso.organization_id == project.organization_id`. `Api.move_project_changeset` muda só `project_id` e não `organization_id` → drift possível.
3. **Enums "stringly-typed" inconsistentes.** `organizations.plan`/`memberships.role` usam `Ecto.Enum`; mas `apis.status/method`, `runs.run_type/status`, `events.event_type`, `plan.status` etc. são `:string` + `validate_inclusion` — **sem check constraint no banco**. Insert via admin/`eval` grava lixo.
4. **PKs mistas.** `users`/`users_tokens`/`versions` são PK inteira; o resto é `binary_id`. Todo FK para users carrega `type: :id` espalhado por ~20 schemas.
5. **Contadores com tripla escrituração.** `conversation.total_events` + `run.event_count` + linhas em `events`. Mantidos à mão; divergem.
6. **`users.last_organization_id`/`last_project_id`** são FKs no banco mas `field :binary_id` solto no schema (sem `belongs_to`).

---

## 2. Estado-alvo (design)

Três frentes, executadas em fases. Cada frente preserva a **excelência arquitetural atual**: facade + `*Queries` + sub-contextos, `@spec` em tudo, fixture-first, invariantes no banco (índices parciais, check constraints, FKs com `on_delete` explícito), LiveViews finas.

### 2.1 Modelo de dados unificado de conversas

Substituir as 15 tabelas por **3**: `agent_conversations`, `agent_runs`, `agent_events`.

**Polimorfismo com integridade referencial real** (não polimorfismo "solto"): colunas FK tipadas e anuláveis por subject + uma **generated column** `subject_id` para endereçamento uniforme + **CHECK** garantindo exatamente um subject coerente com `subject_type`. Isso preserva o `on_delete: :delete_all` (deletar a API apaga suas conversas) — coisa que polimorfismo `subject_type/subject_id` puro perderia.

```sql
-- agent_conversations
CREATE TABLE agent_conversations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subject_type text NOT NULL,              -- 'api'|'flow'|'page'|'playground'|'project'
  organization_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  project_id uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  -- FKs tipadas por subject (todas ON DELETE CASCADE, todas anuláveis):
  api_id uuid REFERENCES apis(id) ON DELETE CASCADE,
  flow_id uuid REFERENCES flows(id) ON DELETE CASCADE,
  page_id uuid REFERENCES pages(id) ON DELETE CASCADE,
  playground_id uuid REFERENCES playgrounds(id) ON DELETE CASCADE,
  -- subject 'project' usa project_id (já presente p/ tenancy)
  subject_id uuid GENERATED ALWAYS AS
    (COALESCE(api_id, flow_id, page_id, playground_id, project_id)) STORED,
  status text NOT NULL DEFAULT 'active',   -- 'active'|'archived'
  archived_at timestamptz,
  title text,
  total_runs integer NOT NULL DEFAULT 0,
  total_events integer NOT NULL DEFAULT 0,
  total_input_tokens integer NOT NULL DEFAULT 0,
  total_output_tokens integer NOT NULL DEFAULT 0,
  total_cost_cents integer NOT NULL DEFAULT 0,
  inserted_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL,
  CONSTRAINT agent_conversations_subject_match CHECK (
    (subject_type = 'api'        AND api_id IS NOT NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
    (subject_type = 'flow'       AND flow_id IS NOT NULL AND api_id IS NULL AND page_id IS NULL AND playground_id IS NULL) OR
    (subject_type = 'page'       AND page_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND playground_id IS NULL) OR
    (subject_type = 'playground' AND playground_id IS NOT NULL AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL) OR
    (subject_type = 'project'    AND api_id IS NULL AND flow_id IS NULL AND page_id IS NULL AND playground_id IS NULL)
  ),
  CONSTRAINT agent_conversations_status_chk CHECK (status IN ('active','archived'))
);
-- "no máximo 1 conversa ativa por subject":
CREATE UNIQUE INDEX agent_conversations_unique_active
  ON agent_conversations (subject_type, subject_id) WHERE status = 'active';
CREATE INDEX agent_conversations_org_idx     ON agent_conversations (organization_id);
CREATE INDEX agent_conversations_project_idx ON agent_conversations (project_id);
```

```sql
-- agent_runs
CREATE TABLE agent_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES agent_conversations(id) ON DELETE CASCADE,
  subject_type text NOT NULL,
  subject_id uuid NOT NULL,                -- denormalizado p/ listar runs por subject sem join (única denormalização que se paga)
  organization_id uuid NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  project_id uuid NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id bigint NOT NULL REFERENCES users(id) ON DELETE RESTRICT,  -- corrige o bug (era nilify_all + null:false)
  run_type text NOT NULL,
  status text NOT NULL DEFAULT 'pending',  -- pending|running|completed|failed|cancelled|partial
  trigger_message text,
  run_summary text,
  error_message text,
  -- métricas comuns (tipadas, cross-agent):
  iteration_count integer NOT NULL DEFAULT 0,
  event_count integer NOT NULL DEFAULT 0,
  input_tokens integer NOT NULL DEFAULT 0,
  output_tokens integer NOT NULL DEFAULT 0,
  cost_cents integer NOT NULL DEFAULT 0,
  model text,
  fallback_model text,
  started_at timestamptz,
  completed_at timestamptz,
  duration_ms integer,
  -- payload variante por agente (segue o padrão já usado por flow_executions.input/output):
  input  jsonb NOT NULL DEFAULT '{}',      -- ex.: definition_before, code_before, config
  output jsonb NOT NULL DEFAULT '{}',      -- ex.: final_code, final_doc, definition_after, code_after
  -- FK específica de API mantida tipada por ter valor de integridade (anulável):
  api_version_id uuid REFERENCES api_versions(id) ON DELETE SET NULL,
  inserted_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL,
  CONSTRAINT agent_runs_status_chk CHECK (status IN ('pending','running','completed','failed','cancelled','partial'))
);
CREATE INDEX agent_runs_conversation_idx ON agent_runs (conversation_id);
CREATE INDEX agent_runs_subject_idx      ON agent_runs (subject_type, subject_id, inserted_at);
CREATE INDEX agent_runs_status_idx       ON agent_runs (status, updated_at);
CREATE INDEX agent_runs_user_idx         ON agent_runs (user_id);
CREATE INDEX agent_runs_org_idx          ON agent_runs (organization_id);
```

```sql
-- agent_events (superset das 5 famílias)
CREATE TABLE agent_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  run_id uuid NOT NULL REFERENCES agent_runs(id) ON DELETE CASCADE,
  conversation_id uuid NOT NULL REFERENCES agent_conversations(id) ON DELETE CASCADE,
  sequence integer NOT NULL,
  event_type text NOT NULL,
  role text,                               -- user|assistant|system|tool (nullable)
  content text,
  -- campos de tool (usados pelo agente API; nulos nos demais):
  tool_name text,
  tool_input jsonb,
  tool_output jsonb,
  tool_success boolean,
  tool_duration_ms integer,
  code_snapshot text,
  test_snapshot text,
  input_tokens integer,
  output_tokens integer,
  cost_cents integer,
  metadata jsonb NOT NULL DEFAULT '{}',
  inserted_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX agent_events_run_sequence_idx ON agent_events (run_id, sequence);
CREATE INDEX agent_events_conversation_idx ON agent_events (conversation_id, inserted_at);
CREATE INDEX agent_events_tool_idx ON agent_events (tool_name) WHERE tool_name IS NOT NULL;
```

**Schemas Elixir** (em `apps/blackboex/lib/blackboex/agent_conversations/`):
`Blackboex.AgentConversations.{AgentConversation, AgentRun, AgentEvent}`. `subject_type`/`status`/`run_type`/`event_type`/`role` como `Ecto.Enum` (validação na app) **e** check constraint (validação no banco). `subject_id` é `field :subject_id, Ecto.UUID, read_after_writes: true` (generated column — não vai no cast).

**Contexto facade** `Blackboex.AgentConversations` com a união das funções das 5 facades atuais, agora parametrizadas por `subject_type` + `subject_id` (ou por um struct `subject`). API pública mínima:

```elixir
@type subject :: %{type: atom(), id: Ecto.UUID.t(), organization_id: Ecto.UUID.t(), project_id: Ecto.UUID.t()}

get_or_create_active_conversation(subject)            :: {:ok, AgentConversation.t()} | {:error, _}
start_new_conversation(subject)                       :: {:ok, AgentConversation.t()} | {:error, _}
archive_active_conversation(subject)                  :: {:ok, AgentConversation.t()} | :noop | {:error, _}
get_conversation(id)                                  :: AgentConversation.t() | nil
get_active_conversation(subject)                      :: AgentConversation.t() | nil
create_run(attrs, pre_id \\ nil)                      :: {:ok, AgentRun.t()} | {:error, _}
get_run(id) / get_run!(id)
mark_run_running(run) / complete_run(run, attrs) / fail_run(run, reason) / cancel_run(run)
update_run_metrics(run, attrs) / touch_run(run_id) / list_stale_runs(ms)   # vindos da facade API
list_runs(conversation_id, opts)
append_event(run, attrs)                              :: {:ok, AgentEvent.t()} | {:error, _}
list_events(run_id, opts) / list_recent_events_for_subject(subject, opts) / list_active_conversation_events(subject, opts)
thread_history(subject, opts)                         :: [%{role: String.t(), content: String.t()}]
next_sequence(run_id)
increment_conversation_stats(conversation, increments)
```

`Blackboex.AgentConversations.AgentConversationQueries` concentra os query builders (união dos 5 `*Queries`). **Contadores:** manter o padrão atual `Repo.update_all(inc:)` por ora (Fase 1 não mexe nisso); avaliar derivação on-the-fly como melhoria opcional (ver §6.5).

### 2.2 Runtime de agente unificado

Namespace novo **`Blackboex.Agents`** (plural = framework genérico) ao lado do legado `Blackboex.Agent` (que vira o adapter de API). Peças:

**a) Behaviour `Blackboex.Agents.Adapter`** — contrato que isola só o que é genuinamente diferente:

```elixir
defmodule Blackboex.Agents.Adapter do
  @moduledoc "Contract every concrete agent implements; the generic engine drives the rest."
  alias Blackboex.Accounts.Scope

  @type subject :: struct()                 # %Api{} | %Flow{} | %Page{} | %Playground{} | %Project{}
  @type run :: Blackboex.AgentConversations.AgentRun.t()
  @type result :: %{required(:summary) => String.t(), optional(any()) => any()}

  @callback subject_type() :: :api | :flow | :page | :playground | :project
  @callback timeout_ms() :: pos_integer()
  @callback authorize(action :: atom(), Scope.t(), subject()) :: :ok | {:error, term()}
  @callback subject_scope(subject()) :: %{id: Ecto.UUID.t(), organization_id: Ecto.UUID.t(), project_id: Ecto.UUID.t()}
  # constrói o contexto/prompt e roda o pipeline LLM; recebe um token_sink p/ streaming:
  @callback run_pipeline(run(), token_sink :: (map() -> :ok), opts :: keyword()) :: {:ok, result()} | {:error, term()}
  # persiste o artefato produzido (ApiFile/Version, Flow.definition, Page.content, Playground.code):
  @callback apply_result(run(), result()) :: {:ok, term()} | {:error, term()}
  # interpreta um chunk de streaming do LLM em uma mensagem de delta padronizada (opcional p/ parsers com estado):
  @callback parse_stream_chunk(state :: term(), chunk :: String.t()) :: {messages :: [map()], state :: term()}
  @callback initial_stream_state() :: term()

  @optional_callbacks [parse_stream_chunk: 2, initial_stream_state: 0]
end
```

**b) Engine genérico** `Blackboex.Agents.Engine` — substitui os 5 `<agent>.ex`/`kickoff_worker.ex`/`session.ex`/`chain_runner.ex`/`stream_manager.ex`:

- `Blackboex.Agents.Engine.start(adapter, subject, scope, message, opts)` — valida, chama `adapter.authorize/3`, enfileira `Blackboex.Agents.KickoffWorker` com `adapter` (módulo) + ids nos args.
- `Blackboex.Agents.KickoffWorker` (Oban, único) — `AgentConversations.get_or_create_active_conversation/1`, `create_run` (com `pre_id` opcional do Project planner), evento `user_message` seq 0, `broadcast {:agent_run_started, ...}`, inicia `Blackboex.Agents.Session`.
- `Blackboex.Agents.Session` (GenServer genérico, sob um único `DynamicSupervisor` + `Registry`) — circuit breaker `LLM.CircuitBreaker.allow?(:anthropic)`, `Task.async_nolink`, timeout = `adapter.timeout_ms()`, delega a `Blackboex.Agents.ChainRunner`.
- `Blackboex.Agents.ChainRunner` — `run_pipeline` → on success: `apply_result`, evento `completed`, `complete_run`, `increment_conversation_stats`, broadcast; on failure: evento `failed`, `fail_run`, broadcast.
- `Blackboex.Agents.StreamManager` — buffering + broadcast unificado, usando `adapter.parse_stream_chunk/2` quando o agente tem parser com estado (ex.: o state machine de fence `~~~json` do Flow).

**c) Adapters concretos** em `Blackboex.Agents.Adapters.{Api, Flow, Page, Playground, Project}` — cada um só com `run_pipeline` (chama o pipeline existente, que **permanece**), `apply_result`, `authorize`, `subject_type`, `timeout_ms`, e parser de stream. Os pipelines/prompts atuais (`code_pipeline.ex`, `definition_pipeline.ex`, etc.) são **reaproveitados como estão** — não reescreva a lógica de LLM.

**d) Project Agent** continua meta-orquestrador (`planner.ex`, `plan_runner_worker.ex`, `recovery_worker.ex` permanecem), mas `plan_runner_worker` passa a despachar via `Blackboex.Agents.Engine.start(adapter, ...)` com `pre_id`. O `broadcast_adapter.ex` **simplifica drasticamente**: todos os filhos agora emitem o mesmo vocabulário em `agent:run:#{child_run_id}`.

**e) Vocabulário de PubSub unificado** (`Blackboex.Agents.Topics`):

```
agent:run:#{run_id}                          # stream + terminal de um run
agent:subject:#{subject_type}:#{subject_id}  # ciclo de vida no nível do subject

Mensagens:
  {:agent_run_started,   %{run_id, subject_type, subject_id}}
  {:agent_delta,         %{run_id, kind, delta, meta}}     # kind: :content|:code|:definition|:tool
  {:agent_event,         %AgentEvent{}}
  {:agent_run_completed, %{run_id, result}}
  {:agent_run_failed,    %{run_id, reason}}
```

### 2.3 Chat web unificado

Um único `BlackboexWeb.Components.Editor.AgentChat` (LiveComponent) + um JS hook + `Phoenix.LiveView.stream` para os eventos, parametrizado por `subject_type`/`subject_id`. Assina `agent:run:#{run_id}` e `agent:subject:...`. Os 5 editores (api/page/playground/flow/project) **embedam** esse componente; deletam-se os 5 `*ChatPanel` bespoke e a lógica de chat duplicada em cada LiveView. Variações de render (cards de plano do Project, diff de código da API) entram como slots/funções de render plugáveis no componente único.

### 2.4 Tenancy endurecida

- **FK composta de tenant** em todo recurso (`apis`, `flows`, `pages`, `playgrounds`, e nas 3 tabelas `agent_*`): `references(:projects, with: [organization_id: :organization_id], match: :full)`. O banco passa a garantir `recurso.organization_id == project.organization_id`. (Segue o guia de multi-tenancy do skill ecto-thinking.)
- **`move_project_changeset`** passa a setar `organization_id` junto (ou a FK composta força o caller a fazê-lo).
- **Bug `on_delete`** corrigido no modelo novo (`agent_runs.user_id` = `:nothing`/`RESTRICT`); as tabelas antigas serão dropadas.
- **Helper de escopo** `Blackboex.Tenancy` com `scope_org(query, scope)` / `scope_project(query, scope)` para parar de repetir `where(...organization_id == ^id...)` em ~15 `*Queries`. Facades aceitam `%Scope{}` onde hoje aceitam `org_id`/`project_id` soltos (migração gradual, não bloqueante).
- **Enums** padronizados para `Ecto.Enum` + check constraint no banco nas tabelas novas; nas tabelas que permanecem (`apis`, `flows`, ...), adicionar check constraints em migration dedicada.

---

## 3. Sequenciamento das fases

Ordem escolhida para **minimizar risco** e respeitar TDD. Cada fase é mergeável sozinha e deixa o sistema verde.

```
Fase 0  Rede de segurança: testes de caracterização ponta-a-ponta dos 5 fluxos + testes faltantes (Flow/Playground conv.)
Fase 1  Tenancy/integridade (independente, alto valor): on_delete, FK composta, check constraints de enum, helper de escopo
Fase 2  Modelo unificado agent_conversations/runs/events + contexto AgentConversations (com adapters de compat. dos 5 facades antigos)
Fase 3  Runtime unificado (Agents.Engine + Behaviour + adapters), 1 agente por vez atrás do engine; remove runtime duplicado
Fase 4  Chat web unificado (1 componente + hook + streams); migra 1 editor por vez
Fase 5  Limpeza: drop das 15 tabelas antigas + 5 facades + 5 runtimes; squash de migrations; AGENTS.md
```

**Regra de ouro:** nunca remova o caminho antigo na mesma fase em que cria o novo. Fases 2–4 mantêm o antigo funcionando atrás de shims; Fase 5 remove.

---

## 4. Fases em detalhe

> Para CADA tarefa: (1) escreva/atualize o teste primeiro e **veja-o falhar**; (2) implemente o mínimo; (3) `make test` + `make lint` verdes; (4) atualize a documentação (`AGENTS.md`/`CLAUDE.md`) afetada. Não marque "done" sem os 4.

### Fase 0 — Rede de segurança (TDD: caracterização)

**Objetivo:** ter testes que travam o comportamento atual antes de refatorar. Hoje `flow_conversations` e `playground_conversations` têm **zero** testes — risco inaceitável para refatorar.

Tarefas:
1. **Fixtures:** confirmar/`criar` fixtures para as 5 famílias (já existem `ConversationsFixtures`, `ProjectConversationsFixtures`, `PageConversationsFixtures`, `FlowConversationsFixtures`, `PlaygroundConversationsFixtures` segundo `CLAUDE.md` — verifique no código e complete o que faltar). Toda inserção em teste via fixture.
2. **Testes de facade faltantes:** escrever testes de contexto para `Blackboex.FlowConversations` e `Blackboex.PlaygroundConversations` cobrindo: get_or_create/archive (índice parcial de "um ativo"), create_run, append_event (unicidade `(run_id, sequence)`), complete_run/fail_run/cancel_run, increment_conversation_stats, thread_history. Espelhe os testes existentes de `PageConversations`/`ProjectConversations`.
3. **Testes de caracterização do runtime** (integração, `@moduletag :integration`): para cada um dos 5 agentes, um teste que: faz mock do LLM (`MockDefaults.stub_llm_client/1`), chama o `start*`, drena Oban (`Oban.Testing`), e asserta: conversa criada, run completado, evento `completed` presente, artefato aplicado (ApiFile/Flow.definition/Page.content/Playground.code/Plan). Esses testes são o **contrato** que as Fases 3–4 precisam manter verde.

**Aceite:** `make test` verde; cobertura nova nas 5 famílias e nos 5 fluxos; nenhum `defp` duplicando fixture (regra do `CLAUDE.md`).

### Fase 1 — Tenancy e integridade (sem tocar no runtime)

Independente das demais; pode ir primeiro e mergear sozinha.

1. **Corrigir `on_delete` bug** (mesmo que as tabelas vão sumir na Fase 5 — corrige o presente e serve de baseline):
   - Migration: em `runs` e `playground_runs`, `drop constraint *_user_id_fkey` e `modify :user_id, references(:users, on_delete: :nothing), null: false`.
   - **Teste primeiro:** teste que cria user + run e tenta `Repo.delete(user)`; hoje deve falhar/rollback; depois da migration o teste afirma o comportamento desejado (delete do user é **bloqueado** com erro claro enquanto houver runs — `:nothing`/RESTRICT). Documente a expectativa.
2. **FK composta de tenant** em `apis`, `flows`, `pages`, `playgrounds`:
   - Migration adiciona `references(:projects, with: [organization_id: :organization_id], match: :full)` (requer índice único `projects (id, organization_id)` — adicione-o).
   - **Teste primeiro:** changeset/insert com `organization_id` divergente do `project.organization_id` deve falhar com `foreign_key_constraint`. Ajuste `move_project_changeset` para escrever `organization_id` coerente; teste de "mover API entre projetos da mesma org" continua passando, "mover para org diferente" falha.
3. **Check constraints de enum** nas tabelas que permanecem: `apis.status/method/template_type/visibility`, `flows.status`, `plans.status`, etc. Migration com `create constraint(...)`. **Teste primeiro:** insert direto via `Repo` com valor inválido deve violar a constraint.
4. **Helper `Blackboex.Tenancy`** (`scope_org/2`, `scope_project/2`) + refatorar 2–3 `*Queries` como prova de conceito (ex.: `ApiQueries`). **Teste primeiro:** testes de query existentes continuam verdes; novo teste do helper.

**Aceite:** migrations reversíveis onde possível; `make test` + `make lint` verdes; Dialyzer limpo; `AGENTS.md` de `apis`/`flows`/tenancy atualizados.

### Fase 2 — Modelo unificado de conversas

1. **Migration** criando `agent_conversations`/`agent_runs`/`agent_events` exatamente como §2.1 (generated column, CHECKs, índices parciais). Não dropar nada ainda.
2. **Schemas** `Blackboex.AgentConversations.{AgentConversation, AgentRun, AgentEvent}` com `Ecto.Enum`, `@spec`, changesets múltiplos (changeset/stats_changeset/completion_changeset/metrics_changeset/archive_changeset/admin_changeset — herde o que as 5 famílias já têm). **Teste primeiro:** testes de schema/changeset (validações, unicidade, check do subject — inserir subject incoerente deve falhar).
3. **Contexto** `Blackboex.AgentConversations` + `AgentConversationQueries` (§2.1). **Teste primeiro:** porte os testes de caracterização das 5 facades para a facade única, parametrizando `subject`.
4. **Fixtures** `AgentConversationsFixtures` (`agent_conversation_fixture/1`, `agent_run_fixture/1`, `agent_event_fixture/1`) + setups nomeados; atualize a tabela de fixtures do `CLAUDE.md`.
5. **Shims de compatibilidade:** reescreva as 5 facades antigas (`Conversations`, `ProjectConversations`, ...) como **finas cascas** que delegam para `AgentConversations` com `subject_type` fixo. Assim o runtime e a web atuais continuam funcionando sem mudança enquanto migramos. Os testes da Fase 0 continuam verdes apontando para as casca-facades.

**Decisão de dados:** pré-launch, **não migrar dados**. Em dev, `make db.reset`. As tabelas antigas só são dropadas na Fase 5.

**Aceite:** novas tabelas + contexto + fixtures; 5 facades antigas viram shims; **todos** os testes da Fase 0 verdes via shim; lint/Dialyzer limpos; `AGENTS.md` do novo contexto criado e referenciado na hierarquia raiz.

### Fase 3 — Runtime de agente unificado

Um agente por vez. Sugestão de ordem: **Playground → Page → Flow → API → Project** (do mais simples ao mais complexo; Project por último por ser meta-orquestrador).

Por agente:
1. Criar `Blackboex.Agents.Adapters.<X>` implementando o behaviour, **reusando** o pipeline/prompts existentes em `<x>_agent/`. **Teste primeiro:** teste de unidade do adapter (authorize, apply_result, parse_stream_chunk).
2. Apontar o entry point público para `Blackboex.Agents.Engine.start(Adapters.<X>, subject, scope, message, opts)`. Mantenha a assinatura pública antiga (`PageAgent.start/3` etc.) delegando ao engine, para não quebrar a web ainda.
3. Migrar o LiveView correspondente para assinar o **tópico unificado** `agent:run:#{run_id}` / `agent:subject:...` (ainda sem trocar o componente — só os tópicos/mensagens). **Teste primeiro:** o teste de caracterização do fluxo (Fase 0) precisa continuar verde com o engine.
4. Deletar `<x>_agent/session.ex`, `kickoff_worker.ex`, `chain_runner.ex`, `stream_manager.ex` desse agente. Manter pipeline/prompts/parser.

Infra compartilhada criada na primeira sub-fase: `Agents.Engine`, `Agents.KickoffWorker`, `Agents.Session` (+ `SessionSupervisor`/`SessionRegistry` únicos na árvore de supervisão — ver `application.ex`), `Agents.ChainRunner`, `Agents.StreamManager`, `Agents.Topics`. **Teste primeiro** cada peça genérica.

**Project Agent (último):** `plan_runner_worker` despacha via `Engine.start(adapter, ..., pre_id: child_run_id)`; reescreva `broadcast_adapter.ex` para consumir o vocabulário unificado (`agent:run:#{child_run_id}` → `:agent_run_completed/:agent_run_failed`). `recovery_worker.ex` passa a ler `agent_runs`.

**Aceite por agente:** testes de caracterização verdes via engine; runtime duplicado daquele agente removido; lint/Dialyzer limpos. Ao fim da fase, **um só** runtime de agente.

### Fase 4 — Chat web unificado

1. `BlackboexWeb.Components.Editor.AgentChat` (LiveComponent) + JS hook + `Phoenix.LiveView.stream` de `agent_events`. Slots para render específico (plan cards, code diff). **Teste primeiro:** teste de LiveView/LiveComponent com `assert_has`/`refute_has` (helpers do `ConnCase`) cobrindo: render de evento, append por stream em PubSub, estado de "rodando", erro.
2. Migrar editores um a um (`playground_live/edit` → `page_live/edit` → `flow_live/edit` → `api_live/edit/chat_live` → `project_agent_live/index`), trocando o `*ChatPanel` bespoke pelo componente único. **Teste primeiro:** testes de LiveView de cada editor continuam verdes.
3. Deletar os 5 `*ChatPanel` e a lógica de chat duplicada.

**Aceite:** uma só implementação de chat; testes `:liveview` verdes; `components/AGENTS.md` atualizado com o componente novo e remoção dos antigos.

### Fase 5 — Limpeza e consolidação

1. Migration dropando as 15 tabelas antigas (`conversations`, `runs`, `events`, `*_conversations`, `*_runs`, `*_events`).
2. Remover as 5 facades-shim, os 5 `*Queries`, os 15 schemas antigos, e quaisquer fixtures/named setups obsoletos. Atualizar `CLAUDE.md` (tabela de fixtures, named setups).
3. Remover `users.last_organization_id`/`last_project_id` soltos? Não — apenas modelá-los como `belongs_to` no schema `User` (são FKs reais no banco). **Teste primeiro.**
4. **Squash de migrations:** colapsar as 75 migrations em um baseline único (pré-launch, sem dados). Gerar a partir do schema final. Validar com `make db.reset` + `make test`.
5. Varredura final de `AGENTS.md` em toda a hierarquia (raiz + cada diretório tocado) e `docs/architecture.md`/`docs/gotchas.md`.

**Aceite:** `grep` não encontra mais referências a `Blackboex.{Page,Flow,Playground,Project}Conversations` nem aos runtimes `*_agent/session|kickoff_worker|chain_runner|stream_manager` removidos; `make test` + `make lint` + `make ci` verdes; documentação consistente.

---

## 5. Contratos-chave (referência para executores)

### 5.1 Árvore de supervisão
Antes: 4 pares `SessionSupervisor`/`SessionRegistry` (Agent/Flow/Page/Playground) + workers Oban por agente. Depois: **um** `Blackboex.Agents.SessionSupervisor` (DynamicSupervisor) + **um** `Blackboex.Agents.SessionRegistry` + **um** `Blackboex.Agents.KickoffWorker`. Atualize `apps/blackboex/lib/blackboex/application.ex` e a config de filas do Oban. Não quebre `rel/overlays/bin/server` nem `Blackboex.Release.migrate`.

### 5.2 Mapa "de → para" de eventos (para o adapter de cada agente)
| Antigo (por família) | Unificado (`agent_events.event_type` / `:agent_delta.kind`) |
|---|---|
| `user_message` | `user_message` |
| `assistant_message` | `assistant_message` |
| `tool_call`/`tool_result` (API) | `tool_call`/`tool_result` (com `tool_*` colunas) |
| `code_snapshot` (API) | `code_snapshot` |
| `content_delta` (Page) | delta `kind: :content` |
| `code_delta` (Playground) | delta `kind: :code` |
| `definition_delta` (Flow) | delta `kind: :definition` |
| `plan_drafted/plan_approved/task_*` (Project) | manter como `event_type` + `metadata`; cards via slot do componente |
| `completed`/`failed`/`canceled` | idem |

`event_type` no banco é o **superset** validado por `Ecto.Enum` + check constraint. Inclua todos os tipos das 5 famílias.

### 5.3 Invariantes que NÃO podem regredir
- "No máximo 1 conversa **ativa** por subject" (índice parcial).
- `(run_id, sequence)` único por run.
- `agent_runs.user_id` nunca aceita delete de user com runs vivos (`:nothing`/RESTRICT).
- `recurso.organization_id == project.organization_id` (FK composta).
- Stats não-negativos; eventos imutáveis (sem `updated_at`).
- Logs de invocação imutáveis (não tocados aqui).

---

## 6. Decisões de design e alternativas (racional)

1. **FK tipadas + generated column vs. polimorfismo solto.** Escolhido o primeiro para **preservar `on_delete: :delete_all`** e integridade referencial — coerente com a disciplina "invariantes no banco" do projeto. Custo: 4 colunas FK anuláveis + 1 CHECK + 1 generated column. Aceitável.
2. **`input`/`output` JSONB para payload variante dos runs.** Segue o padrão já existente em `flow_executions.input/output`. Evita tabela larga e esparsa. Campos cross-agent (tokens, timing, status, model) ficam tipados.
3. **Behaviour vs. protocol.** Behaviour: o "tipo" é o módulo adapter conhecido em tempo de enfileiramento (vai nos args do Oban como string do módulo). Protocol exigiria struct polimórfico em runtime — desnecessário.
4. **Reusar pipelines existentes.** A lógica de LLM/prompt é o que há de mais testado e específico; o plano unifica **orquestração**, não reescreve pipelines.
5. **Contadores denormalizados (opcional, fora do caminho crítico):** considerar trocar `total_*`/`event_count` por views/contagem on-the-fly numa fase futura. Não bloquear este plano.
6. **Squash de migrations só no fim:** durante o trabalho, migrations incrementais (cada uma reversível quando viável). Pré-launch permite o colapso final.

---

## 7. Riscos e mitigações

| Risco | Mitigação |
|---|---|
| Refatorar runtime sem rede de teste | Fase 0 cria testes de caracterização ANTES de qualquer mudança |
| Generated column / CHECK incompatível com Ecto | Validar com migration isolada + teste de schema cedo na Fase 2; `read_after_writes: true` no `subject_id` |
| Oban: jobs em voo durante cutover | Pré-launch sem tráfego; `make db.reset`; drenar filas em dev |
| Divergência de comportamento entre agentes ao unificar | Migrar 1 agente por vez (Fase 3), mantendo os outros no caminho antigo |
| Quebra de tenancy ao introduzir FK composta | Teste primeiro com org divergente; rodar suite completa |
| Dialyzer/Credo após mover muitos módulos | `make lint` ao fim de cada tarefa; nunca acumular |

---

## 8. Checklist de verificação por fase (para o executor marcar)

- [x] Fase 0 — testes de caracterização dos 5 fluxos + facades Flow/Playground; `make test` verde
- [x] Fase 1 — on_delete corrigido; FK composta; check constraints; helper de escopo; lint/Dialyzer limpos
- [ ] Fase 2 — `agent_*` tabelas/schemas/contexto/fixtures; 5 facades viram shims; testes da Fase 0 verdes via shim
- [ ] Fase 3 — `Agents.Engine`+behaviour+5 adapters; runtime duplicado removido; testes de caracterização verdes via engine
- [ ] Fase 4 — `AgentChat` único + hook + streams; 5 editores migrados; 5 painéis antigos removidos
- [ ] Fase 5 — drop das 15 tabelas + 5 facades + 15 schemas; squash de migrations; `users.last_*` como `belongs_to`; toda `AGENTS.md`/`docs` atualizada; `make ci` verde

---

## 9. Comandos de verificação (do `CLAUDE.md`)

```bash
make test            # suite completa
make lint            # format + credo (strict) + dialyzer
make precommit       # compile + format + test
make ci              # CI paralela completa (use antes de fechar uma fase)
mix test path:linha  # teste único durante TDD
make db.reset        # recriar banco em dev (pré-launch, sem dados a preservar)
```

> Nenhum `git commit` sem o usuário pedir. Ao terminar uma fase, rode `make ci`, relate evidências (saída dos testes) e aguarde instrução.
