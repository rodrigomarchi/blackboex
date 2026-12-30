import { createServer } from 'node:http';
import { AddressInfo } from 'node:net';

/** The site of somebody else, in another origin, with `code` in its page. */
export async function startOtherSite() {
  let code = '';
  const server = createServer((_request, response) => {
    response.writeHead(200, { 'content-type': 'text/html' });
    response.end(`<!doctype html><html><head><title>Bike shop</title>
      <meta name="viewport" content="width=device-width"></head>
      <body style="font:16px Georgia;margin:0 auto;max-width:720px;padding:32px;color:#222">
      <h1>The bike shop</h1><p>We sell and repair bikes since 1987.</p>
      <div id="place">${code}</div><p>See you soon.</p></body></html>`);
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  return {
    url: `http://127.0.0.1:${(server.address() as AddressInfo).port}`,
    show: (html: string) => (code = html),
    close: () => server.close(),
  };
}
