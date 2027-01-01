Blackboex has no AI of its own. Each project connects a provider with its own key, and pays the provider for what it uses. Without one, everything that does not use AI works.

## Connect one

1. Open [LLM Integrations]({{screen:/settings/integrations}}).
2. Choose the provider. There are more than 50, and also local servers such as Ollama, where nothing leaves your machine.
3. Give the key, and choose the model. The list shows the size and the price of each one.
4. Choose **Test**, to see that it answers.

The key is saved encrypted, and nobody can read it again.

## More than one

A project can have many, and one is in use. It serves everything: the chats of the editors, the AI step of the flows, and the repairs. To change, choose **Use** in another one.

This is useful to compare models, or to have a second provider for when the first one is down.

## Which model?

- To write APIs and flows, choose a strong model. A weak one takes more tries.
- For the AI step, try a small one first. To classify a message or to write a short reply, it is often enough.

## How much it costs

[AI spending]({{page:ai_spending}}) shows what each flow, chat and agent cost, and stops the AI at the limit that you choose.

> [!NOTE]
> When a provider fails many times in a row, Blackboex stops calling it for half a minute, and then tries again by itself.
