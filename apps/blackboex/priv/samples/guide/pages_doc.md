Pages keep what people need to know about a project, next to the project: how a process works, what to do when it fails, who decides. This guide is made of them.

## Create one

Open [Pages]({{screen:/pages}}) and choose **New page**. Start from **Empty page**, from a model such as **Meeting notes** or **Project plan**, or from **Describe it**, where AI writes the first version.

Pages go one inside the other, up to five levels. In the list, drag a page by its dots to change its place, or use **Move up** and **Move down** in its menu. **New page inside** starts one there.

## Write

Write as in any editor. Type `/` for the list of what you can add: titles, lists, tasks, tables, quotes, code, images and diagrams. Select a text to change how it looks or to make a link. Everything saves by itself.

You can also paste Markdown, and it becomes a formatted page.

A diagram is a code block in the language Mermaid:

```mermaid
flowchart LR
  request[Request] --> check{Above 1000?}
  check -->|yes| person[A person decides]
  check -->|no| done[Approved]
```

## Ask the AI

The chat on the side writes a page from some notes, summarizes, or changes the tone. In a page that has text, you see the lines that change, in red and green, and **Whole text** shows the page as it would be. Then accept it or not.

It can also answer a question about the page, and nothing changes. The AI sees only this page and what you write: when a fact is missing, such as a price, it leaves a mark like *[price]* for you to fill.

See [Build with AI]({{page:ai_agents}}).

## Good pages to have

- *For who uses it:* what the form or the chat does, and how long it takes.
- *For who keeps it running:* what to do when the flow fails, and who to call.
- *For who changes it:* why it works like this.

> [!TIP]
> The pages of this guide cannot be edited, because they update with the product. To use one as a start, choose **Make a copy**.
