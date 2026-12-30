import { createServer, IncomingHttpHeaders } from 'node:http';
import { AddressInfo } from 'node:net';
import { Page } from '@playwright/test';
import { IntegrationsPage } from '../pages/IntegrationsPage';
import { SeededWorkspace } from './workspace';

export type AiRequest = {
  path?: string;
  headers: IncomingHttpHeaders;
  body: Record<string, unknown>;
};

/**
 * An OpenAI-compatible server, so the real client runs with no key and no network. `answer` gets
 * the request and returns the text of the model, or an object: the fields that a step asks for, or
 * the arguments for its only tool. `meaning` gives the numbers of a text. With `wordDelay`, a model
 * that streams takes that many milliseconds for each word.
 */
export async function startAiServer(
  answer: (request: AiRequest) => string | object,
  meaning: (text: string) => number[] = () => [1],
  { wordDelay = 0 }: { wordDelay?: number } = {},
) {
  const requests: AiRequest[] = [];

  const pause = () => new Promise((resolve) => setTimeout(resolve, wordDelay));

  const server = createServer((request, response) => {
    let body = '';
    request.on('data', (chunk) => (body += chunk));
    request.on('end', async () => {
      const received = { path: request.url, headers: request.headers, body: JSON.parse(body) };
      requests.push(received);
      if (request.url?.endsWith('/embeddings')) {
        const texts = [received.body.input].flat() as string[];
        const data = texts.map((text, index) => ({
          object: 'embedding',
          index,
          embedding: meaning(text),
        }));
        const usage = { prompt_tokens: 3, total_tokens: 3 };
        response.writeHead(200, { 'content-type': 'application/json' });
        response.end(JSON.stringify({ object: 'list', data, model: 'local', usage }));
        return;
      }
      const given = answer(received);
      const content = typeof given === 'string' ? given : null;
      const usage = { prompt_tokens: 3, completion_tokens: 1, total_tokens: 4 };
      const base = { id: '1', model: 'local-model' };

      if (received.body.stream) {
        response.writeHead(200, { 'content-type': 'text/event-stream' });
        const send = (data: unknown) => response.write(`data: ${JSON.stringify(data)}\n\n`);
        const chunk = (delta: object, finish: string | null) => ({
          ...base,
          object: 'chat.completion.chunk',
          choices: [{ index: 0, delta, finish_reason: finish }],
        });
        const { tool_calls = [] } = fieldsCall(received, given);
        for (const [index, call] of tool_calls.entries())
          send(chunk({ role: 'assistant', content: null, tool_calls: [{ index, ...call }] }, null));
        // With a delay, a word at a time, as a real model
        const words = wordDelay && content ? content.split(/(?<= )/) : [content];
        for (const word of tool_calls.length ? [] : words) {
          send(chunk({ role: 'assistant', content: word }, null));
          if (wordDelay) await pause();
        }
        send({ ...chunk({}, tool_calls.length ? 'tool_calls' : 'stop'), usage });
        response.end('data: [DONE]\n\n');
      } else {
        response.writeHead(200, { 'content-type': 'application/json' });
        const message = { role: 'assistant', content, ...fieldsCall(received, given) };
        response.end(
          JSON.stringify({
            ...base,
            choices: [{ index: 0, message, finish_reason: 'stop' }],
            usage,
          }),
        );
      }
    });
  });

  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address() as AddressInfo;
  return { requests, url: `http://127.0.0.1:${port}/v1`, close: () => server.close() };
}

// An object is a call of the only tool that the client sends
function fieldsCall({ body }: AiRequest, given: string | object): { tool_calls?: object[] } {
  if (typeof given === 'string') return {};
  const [tool] = body.tools as { function: { name: string } }[];
  const call = { name: tool.function.name, arguments: JSON.stringify(given) };
  return { tool_calls: [{ id: 'call_1', type: 'function', function: call }] };
}

/** Makes a project use the server of `startAiServer`. */
export async function connectAiServer(page: Page, workspace: SeededWorkspace, url: string) {
  const integrations = new IntegrationsPage(page);
  await integrations.open(workspace);
  const form = page.locator('#llm-integration-form');
  await form.locator('#integration_provider').selectOption('vllm');
  await form.getByLabel('Name (optional)').fill('My server');
  await form.getByLabel('Model', { exact: true }).fill('local-model');
  await form.getByLabel('Base URL', { exact: true }).fill(url);
  return { form, row: integrations.row('vllm') };
}
