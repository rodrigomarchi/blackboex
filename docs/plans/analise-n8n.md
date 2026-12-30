# Blackboex e n8n: análise e direção de produto

> **Data:** 2026-12-29, sobre o commit `9bd2678`.
> **Status:** análise para retomar depois. A ordem das entregas é uma proposta, nada foi iniciado.
> **Fontes:** a coluna do Blackboex vem da leitura do código. A do n8n mistura documentação,
> buscas e conhecimento geral. Confira os dados do n8n antes de publicar qualquer comparação.

## Resumo

O Blackboex já tem a base de uma plataforma de automação e está à frente do n8n em
transformar texto em API, na variedade do que a IA constrói e na licença. Falta rodar
automações sem supervisão, ter agentes de IA dentro dos flows e depurar melhor.

Posicionamento proposto:

> **Descreva o processo; a IA constrói, roda e conserta, no seu servidor.**

## Decisão: conectores ficam fora do foco

Não vamos disputar a quantidade de integrações com sistemas externos. A IA escreve uma
integração com facilidade, então isso deixou de ser um diferencial.

A decisão cria um pré-requisito: o código dentro do flow precisa fazer chamadas HTTP. Hoje a
allowlist de `LLM.SecurityConfig` não permite, e só o nó `http_request` acessa a rede.
`Playgrounds.Http` serve de base: bloqueia IPs privados, mas aceita só 5 chamadas por
execução, com 3 s de timeout e 64 KB de resposta.

## Lado a lado

| Área | Blackboex hoje | n8n | À frente |
|---|---|---|---|
| Editor visual | Drag-and-drop e 11 tipos de nó, com sub-flow, for-each e condição | Mais maduro: fixar dados, rodar um só nó, arrastar campos | n8n |
| Gatilhos | Webhook e manual. "Schedule" é só uma opção na tela | Cron, webhook, formulário, chat, e-mail | n8n |
| Código | Elixir em sandbox | JavaScript e Python | n8n, em público |
| IA que constrói | Gera flows, APIs, páginas e playgrounds, com plano para aprovar | Gera workflows | **Blackboex** |
| IA dentro do flow | Só por HTTP | Agente com tools, memória, RAG e MCP | n8n |
| Criar APIs | Texto vira API com testes, OpenAPI, versões, chaves e métricas | Webhook com resposta | **Blackboex** |
| Dados | Estado durante a execução | Tabelas internas, arquivos e binários | n8n |
| Operação | Histórico por execução e por nó | Também reexecuta, tem flow de erro e versões | n8n |
| Templates | 28 de flow e 19 de API | Milhares, da comunidade | n8n |
| Páginas e playgrounds | Integrados ao projeto | Sem equivalente direto | **Blackboex** |
| Times | Organizações, projetos e papéis, tudo grátis | Mais recursos, mas SSO e ambientes são pagos | Empate |
| Licença | MIT | Restringe white-label e hospedagem paga | **Blackboex** |

## O que muda por ser Elixir

- **A favor:** a BEAM lida bem com muitos flows simultâneos, conexões longas, tempo real e
  agentes supervisionados. O Oban usa o Postgres, então a fila não exige Redis, como no n8n.
- **Contra:** pouca gente escreve Elixir, e não temos o ecossistema do npm.
- **Consequência:** ninguém deve precisar saber Elixir para usar o produto. A IA escreve o
  código, e expressões simples cobrem o dia a dia.

## O que construir

| # | Feature | O que inclui |
|---|---|---|
| 1 | Flow que roda sozinho | Agendamento, retry por nó, flow de erro, esperas de dias, HTTP no código |
| 2 | Agente dentro do flow | Nós de LLM e de agente, saída estruturada, aprovação humana |
| 3 | Tudo vira tool | Cada API e flow vira tool dos agentes e é exposto por MCP |
| 4 | Depurar e evoluir | Rodar um nó, reexecutar de um ponto, comparar versões, "corrigir com IA" |
| 5 | Dados | Tabelas por projeto, usadas por flows, APIs e agentes; arquivos |
| 6 | Interface para pessoas | Formulário, chat e tela de aprovação publicáveis |

## Onde podemos passar na frente

1. **Automação que se conserta.** O flow falha, a IA lê a entrada e o erro, propõe a correção,
   testa com os dados reais e pede aprovação. Já existem o histórico, os agentes e a aprovação
   de planos. É a aposta mais forte.
2. **Um pedido, um sistema inteiro.** "Quero um processo de reembolso" gera tabela, formulário,
   flow, API e documentação. Flow, API e páginas já existem; faltam tabelas e formulários.
3. **Agentes de longa duração.** Cada agente pode ser um processo supervisionado, com streaming
   ao vivo. O estado precisa ficar no Postgres para sobreviver a um restart.

## Ordem proposta

1. **Rodar de verdade:** agendamento, retry, flow de erro e HTTP no código.
2. **Agentes:** nós de LLM e de agente, com APIs e flows como tools. Muda a percepção do produto.
3. **Consertar:** reexecução, versões e "corrigir com IA".
4. **Sistema inteiro:** tabelas, formulários e chat.

## Perguntas em aberto

- Qual sandbox e quais limites valem para HTTP no código do flow?
- Quais segredos o código pode ler, e como evitar que apareçam no histórico?
- A linguagem de expressões simples seria um subconjunto de Elixir ou algo próprio?
- O "corrigir com IA" sempre pede aprovação ou pode agir sozinho em alguns casos?
- As tabelas por projeto ficam em JSONB ou em tabelas reais do Postgres?

## Próximo passo

Detalhar a primeira entrega em um plano técnico, começando pelo agendamento.

## Referências do n8n

- [Repositório](https://github.com/n8n-io/n8n)
- [Recursos da edição Community](https://docs.n8n.io/deploy/host-n8n/community-edition-features/)
- [FAQ da licença](https://docs.n8n.io/n8n-community-license/community-license/license-faq)
