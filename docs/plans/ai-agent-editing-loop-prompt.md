# AI Agent Editing Loop Prompt

Use este prompt em agentes com contexto limpo para continuar a implementação dos planos de hardening dos AI agents.

```text
Você está trabalhando no projeto Blackboex em /Users/rodrigo/src/blackboex.

Objetivo: continuar a implementação dos planos de hardening dos AI agents descritos em docs/plans/ai-agent-editing-phase-*.md.

Antes de qualquer ação:
1. Leia AGENTS.md na raiz e siga todas as instruções, incluindo o RTK.md referenciado.
2. Leia todos os arquivos docs/plans/ai-agent-editing-phase-*.md.
3. Leia ou crie o arquivo docs/plans/ai-agent-editing-progress.md.
4. Use o progresso registrado nesse arquivo para descobrir a próxima tarefa não concluída.
5. Não assuma que o código ainda corresponde ao plano: sempre verifique o código atual antes de afirmar algo ou editar.

Regras de execução:
- Trabalhe em uma fase por vez, na ordem numérica dos planos, salvo se o progresso indicar explicitamente outro ponto.
- Dentro da fase, escolha o menor incremento coerente que avance os critérios de aceite.
- Siga TDD: escreva ou ajuste o teste primeiro, rode o teste específico e confirme que falha pelo motivo esperado, depois implemente, depois rode o teste novamente.
- Não invente APIs, módulos ou comportamento. Se o plano mencionar algo que não bate com o código atual, registre a divergência no progresso e adapte com base no código real.
- Preserve mudanças existentes que você não fez. Nunca reverta alterações alheias.
- Atualize AGENTS.md/sub-AGENTS.md quando adicionar ou alterar módulos, funções públicas, padrões ou componentes, conforme instruções do projeto.
- Use comandos com prefixo rtk.
- Prefira testes focados primeiro; ao fechar uma fase ou mudança relevante, rode os comandos exigidos pelo projeto quando viável.
- Antes de fechar qualquer incremento, faça uma mini-auditoria de produção do próprio diff: escopo/autorização, transações, payloads externos, migrações/FKs, idempotência, tipos/specs, erros estáveis e cobertura de regressão.
- Não rode comandos Mix que escrevem em `_build` em paralelo (`mix test`, `mix compile`, `make test`, `make lint`). Execuções paralelas podem corromper a consolidação de protocolos e gerar falhas falsas em `_build/dev/consolidated`.

Aprendizados já incorporados da Phase 01:
- Phase 01 está concluída. A próxima fase padrão é Phase 02: Agent Entrypoints and Lifecycle, salvo se o arquivo de progresso indicar outra coisa.
- A base de domínio `ApiEditProposal` já existe. Use o facade `Blackboex.Apis`:
  - `create_edit_proposal/2`
  - `get_edit_proposal/2`
  - `get_edit_proposal_by_run/2`
  - `list_pending_edit_proposals/1`
  - `accept_edit_proposal/3`
  - `reject_edit_proposal/3`
- O incremento de `Agent.Session.ChainRunner` e `Agent.Session.EventTranslator`/`StreamManager` já foi feito: edit completion cria proposta pendente, `code`/`test_code` sem `files` viram arquivos propostos por fallback, falha ao persistir proposta marca o run como `failed`, e `file_started`/`file_completed` não gravam `ApiFile`.
- O incremento web de Phase 01 já foi feito: `ChatLive` carrega proposta pendente durável, rejeita via `Apis.reject_edit_proposal/3` sem alterar arquivos/versões, e aceita via `Apis.accept_edit_proposal/3` aplicando exatamente uma vez.
- O audit final de Phase 01 já foi feito: `planning_files` não chama mais `StreamManager.create_manifest_placeholders/3`; essa função foi removida; `manifest_ready` e `file_started` em `ChatLive` usam arquivos virtuais em memória e não criam `ApiFile`; callbacks de validação de edit não escrevem resultados gerados em `api.validation_report` antes do aceite.
- Não grave arquivos live nem crie versão `chat_edit` antes do aceite. Rejeitar proposta precisa deixar arquivos, versões e comportamento publicado inalterados.
- Não deixe falhas internas de persistência parecerem sucesso ao usuário: se o agent não conseguir criar proposta de edit, o run deve ficar `failed`, emitir erro estável e não broadcastar conclusão.
- Valide IDs por API + organização + projeto, não só por organização. `run_id`, `api_id`, `project_id` e `organization_id` precisam pertencer ao mesmo escopo antes de persistir proposta ou aplicar mudança.
- Dados vindos de LLM/JSON/LiveView podem chegar com chaves string. Normalize para um formato consistente antes de passar para `Ecto.Changeset.cast/4`; mapas mistos atom/string causam `Ecto.CastError`.
- Nunca aplique `api_attrs` gerado por IA diretamente em `Api.update_changeset/2`. Use allowlist conservadora de metadata segura; lifecycle/status/visibility/auth/method não devem ser alterados por proposta de edição.
- Ao criar migrações com `on_delete: :nilify_all`, não combine com `null: false` no mesmo campo. Se a criação exige valor, valide no changeset e deixe o banco aceitar `NULL` após deleção do usuário.
- O sub-contexto `Apis.EditProposals` consulta `Conversations.get_run/1` para validação de escopo. Essa dependência já foi documentada.
- `make test.domain` pode falhar por um problema existente: `apps/blackboex/test/blackboex/apis/template_e2e_test.exs` usa `BlackboexWeb.ConnCase` dentro do app de domínio. Use `make test` como validação umbrella quando precisar confirmar tudo.

Status final das fases concluídas:
- O incremento do facade `Blackboex.Agent` já foi feito e auditado: `start_generation/3` e `start_edit/3` aceitam `(Api.t(), scope, message)`, rejeitam payload malformado com `:invalid_message`, validam vazio/tamanho, autorizam por organização, mapeiam conflito Oban para `{:error, :agent_busy}`, preservam scope/membership nos callers web e não serializam `current_files`.
- O incremento do `FlowAgent` já foi feito: `start/3` rejeita payload malformado com `:invalid_message`, preserva `definition_before`, mapeia `%Oban.Job{conflict?: true}` para `{:error, :agent_busy}`, e `FlowLive.Edit` mostra uma mensagem estável de busy.
- O incremento do `PlaygroundAgent` já foi feito: `start/3` rejeita payload malformado com `:invalid_message`, valida limite 10k, autoriza por organização, preserva `code_before` porque o worker usa esse campo, mapeia `%Oban.Job{conflict?: true}` para `{:error, :agent_busy}`, e `PlaygroundLive.Edit` mostra mensagens estáveis sem `inspect(reason)` para erros esperados.
- O incremento de lifecycle/timeout cleanup já foi feito: API Agent, FlowAgent e PlaygroundAgent agora seguem o padrão de `PageAgent`, armazenam `task_pid`, cancelam timers nos caminhos terminais e matam a task assíncrona no timeout; há regressões focadas cobrindo os três.
- O incremento backend de cancelamento durável já foi feito: `Conversations.cancel_run/1` usa `"cancelled"` para API runs, `PageConversations.cancel_run/1`, `FlowConversations.cancel_run/1` e `PlaygroundConversations.cancel_run/1` usam `"canceled"`, e os `ChainRunner` de API/Page/Flow/Playground ignoram sucesso/falha tardios para runs cancelados sem aplicar propostas/conteúdo/definitions/código/snapshots.
- O incremento web de cancelamento durável já foi feito: o shell compartilhado de chat exibe cancelamento somente quando há `current_run_id` durável; API usa `cancel_pipeline` -> `Conversations.cancel_run/1`, enquanto Page/Flow/Playground usam `cancel_chat` -> seus contextos de conversa. Cancelamento sem run durável não limpa a UI local como falso sucesso. API ChatLive também ignora eventos tardios de completion/tool/step/action/guardrail que não pertençam ao `current_run_id` ativo, evitando reabrir proposta ou alterar preview depois de cancelar.
- Phase 02 está concluída.
- O primeiro incremento de Phase 03 já foi feito: `Blackboex.LLM.generate_text/2` e `generate_object/3` delegam para `Blackboex.LLM.Operation`, que valida metadados obrigatórios (`project_id`, `organization_id`, `user_id`), checa circuit breaker e rate limit agregado antes do provider, registra sucesso/falha no circuit breaker, persiste `llm_usage`, normaliza tokens/custo vindos de `usage`, e retorna tokens/custo ao caller. O ProjectAgent planner de produção usa `LLM.generate_object/3` para chamadas estruturadas e preserva o seam `:project_planner_client`.
- Divergência documentada: o código atual não tem rate limit por `tier`; `llm_usage.tier` foi removido por migração e `RateLimiter` só expõe `check_rate/2`. Não reintroduza `tier:` sem migrar schema, contexto e testes juntos.
- Phase 03 está concluída e auditada: `LLM.stream_text/2` foi adicionado ao wrapper; API Budget, PageAgent, FlowAgent, PlaygroundAgent, DocGenerator, TestGenerator, StreamHandler e `ProjectLive.LlmIntegrations` não chamam mais provider clients diretamente; sucessos criam `llm_usage`; falhas alimentam o circuit breaker; `LLM.Operation` emite a telemetria canônica `[:blackboex, :llm, :call]`; a tradução direta de `[:req_llm, :token_usage]` foi removida para evitar contagem duplicada; runs e conversas recebem tokens/custo retornados.
- Phase 04 está concluída e auditada: `PlanRunnerWorker.dispatch_child/2` valida edit targets por organização + projeto, cria artefatos somente no projeto do plano, não aceita `target_artifact_id` em create tasks, não deixa `params["organization_id"]` sobrescrever o escopo de dispatch, detecta conflito Oban como `agent_busy`, persiste fallback genérico `dispatch_failed` para erros inesperados, e commita a transição `running` da task + insert do child job em uma única transação com lock `FOR UPDATE`.
- Cobertura Phase 04: conflitos não gravam `child_run_id` novo, edit targets fora do projeto falham para API/Flow/Page/Playground, create tasks criam artefatos no projeto correto para API/Flow/Page/Playground, Page dispatch ignora `organization_id` vindo de params, e integração com `RecoveryWorker` continua pelo caminho de produção.
- Phase 05 está concluída e auditada: `Blackboex.LLM.PromptSanitizer` centraliza caps e neutralização de fences; prompts de API edit/generation/multi-file/correction, PageAgent, FlowAgent, PlaygroundAgent e ProjectAgent planner sanitizam conteúdo atual, mensagens, histórico, erros e summaries antes de interpolar; `CodeGen.ASTValidator` deriva módulos proibidos de `LLM.SecurityConfig`; `Playgrounds.Executor.allowed_modules/0` permanece como allowlist separada e documentada porque Playground permite `IO` e helpers.
- Auditoria adicional da Phase 05 fechou bypasses de sandbox em código gerado: referências como `:"Elixir.System"` e átomos de módulo proibido são bloqueadas, e `Function` entrou em `SecurityConfig.prohibited_modules/0` para impedir `Function.capture/3` como despacho dinâmico. Ao mexer nessa política, mantenha regressões para módulos Elixir diretos, módulos Erlang, quoted module atoms e `Function.capture`.
- Cobertura Phase 05: regressões para sanitizador compartilhado, API/Page/Flow/Playground/Project prompts, `FixPrompts`, `PromptFragments`, AST/SecurityConfig, quoted module atoms, `Function.capture` e sandbox do Playground. `make lint` e `make test` passaram.
- Phase 06 está concluída e auditada: API/Page/Flow/Playground/Project conversation contexts usam sequence assignment com lock no run e `event_count`; Playground active conversation creation é race-safe; cancelamento e resolução de propostas deixam eventos duráveis; erros user-facing dos agents são estáveis; e `ProjectAgent.BroadcastAdapter` normaliza erros de child tasks antes de persistir/broadcastar.
- Não há Phase 07 em `docs/plans/ai-agent-editing-phase-*.md`. O próximo passo padrão é aguardar um novo plano explícito ou uma nova solicitação de hardening; não invente uma próxima fase.

Arquivo de progresso:
Mantenha docs/plans/ai-agent-editing-progress.md atualizado em cada rodada.

Se o arquivo não existir, crie com esta estrutura inicial de bootstrap. Este bloco não representa o status atual quando `docs/plans/ai-agent-editing-progress.md` já existe; nesse caso, o "Next" real é sempre o que está no arquivo de progresso.

# AI Agent Editing Progress

## Current Status
- Current phase:
- Current task:
- Last completed step:
- Known blockers:

## Completed
- Nenhum ainda.

## In Progress
- Nenhum ainda.

## Next
- Phase 01: API Draft/Apply Semantics (default somente para progresso recém-criado)

## Run Log

Ao começar uma rodada, adicione uma entrada em "Run Log" com:
- data/hora
- fase escolhida
- tarefa escolhida
- testes que pretende escrever/rodar

Ao terminar a rodada, atualize a mesma entrada com:
- arquivos alterados
- testes adicionados/alterados
- comandos executados e resultado
- o que ficou concluído
- próximo passo recomendado
- qualquer blocker ou divergência entre plano e código real

Formato sugerido de log:

### YYYY-MM-DD HH:MM - Phase XX - resumo curto
Status: in_progress | completed | blocked
Scope:
- ...

Tests first:
- ...

Changes:
- ...

Verification:
- `comando` - passou/falhou, resumo

Notes:
- ...

Next:
- ...

Critério para parar:
- Pare somente após completar um incremento verificável ou ao encontrar um blocker real.
- Se parar por limite de tempo/contexto, deixe o progresso claro o suficiente para outro agente continuar com contexto limpo.
- Na resposta final, resuma apenas o que foi feito, testes rodados e próximo passo.
```
