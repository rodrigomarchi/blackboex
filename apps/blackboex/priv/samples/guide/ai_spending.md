Each call to an AI model costs a little, and a chat that many people use, or a flow that runs every minute, makes many of them. [AI spending]({{screen:/usage/spending}}) shows where the money goes, and a limit stops the AI before the bill is a surprise.

## See where the money goes

The page has the total of the month and what each day cost. Below, one list for each question:

- **Flows**: what the AI steps and the searches in documents of each flow cost
- **Chats and forms**: what each one cost, with the flows that its flow calls
- **AI agents and documents**: the AI that builds APIs, flows, pages and playgrounds, and the reading of [documents]({{page:knowledge}})
- **Models**: the ones that answered

Use the arrows to see other months. The [page of the organization]({{org:/usage/spending}}) adds up its projects.

## Set a limit

1. Open [AI spending]({{screen:/usage/spending}}) and choose **Set a monthly limit**.
2. Write how many US dollars the project can spend in a month.
3. To give a flow its own limit, choose **Limit** in its row.

This project has a limit of $20, and [Support Assistant]({{flow:support_assistant}}) has one of $5. Change them to see how they work.

A flow stops when it gets to its limit or when the project gets to its own, whichever comes first. Give one to a flow that answers a public chat: a busy day there does not stop the rest of the project.

## What happens at the limit

- From **80%** on, the pages of the project show a warning at the top.
- At **100%**, the next call to a model does not start. The AI step fails with a message that says why, and the chat of an editor says the same. In a public chat, people only read that there is no answer.
- The searches in documents continue by words, without the search by meaning.
- Everything that does not use AI continues.

The AI works again on the first day of the next month, or as soon as somebody raises the limit. To continue a run that failed, open it in **History** and choose **Run again**.

> [!NOTE]
> Nobody knows what a call costs before it ends. The one that passes the limit still ends, so a project can spend a little more than its limit.

## Calls that fail

A call that fails can also have a cost, for example when the connection ends in the middle of the answer. The provider does not say how much, so it counts as $0, and the page says how many there are. For a limit that never fails, set one in the account of the provider too.

## Models without a price

The price comes from the catalog of models. When the catalog does not know the model, its calls count as $0 and no limit stops them. The page says when this happens. Write the prices in **Model limits and prices**, in the [integration]({{screen:/settings/integrations}}).

> [!TIP]
> Do you want to know when a flow stops? Choose the flow that runs when it fails, in **Automation**. See [Flows]({{page:flows}}).
