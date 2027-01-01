An API that compiles can already be called by the project, to test it. Publishing opens it to other systems.

The tab **Run** never needs a key, also after you publish. Paste one in **Auth** to test the key itself.

## Publish

In the tab **Publish** of the API, choose **Publish API**. The first time, Blackboex creates a key for it and shows it once. Copy it.

## Call it

The address has the organization, the project and the API:

```bash
curl -X POST "http://localhost:4010/api/ORGANIZATION/PROJECT/API" \
  -H "authorization: Bearer YOUR_KEY" \
  -H "content-type: application/json" \
  -d '{"value": 10}'
```

The key also works in the header `x-api-key`. To let anyone call it, turn off **Require API key**.

## Keys

[API Keys]({{screen:/settings/api-keys}}) has the keys of all the APIs of the project, and when each one was last used. Open one to see its numbers, to change it for a new one, or to revoke it.

> [!IMPORTANT]
> A key is shown only once. Blackboex keeps only what it needs to recognize it. When you lose one, create another.

## Limits

| For | In a minute |
|---|---|
| Each caller, by its IP | 100 calls |
| Each key | 60 calls |
| Each API | 1000 calls |

Above that, the answer is 429, and says when to try again.

## Versions

Each time you save, or accept what the AI wrote, there is a new version. In **Versions** you can see any of them, and **Publish this version** brings an old one back. The change happens without stopping the calls.

## Documentation

With **Public page** on, the API has a page that explains it, a Swagger page to try it, and its OpenAPI description, for the tools of who calls it.

## Watch it

The tab **Metrics** shows calls, errors and how long they take. [Usage]({{screen:/usage/apis}}) has the same for all the APIs of the project.
