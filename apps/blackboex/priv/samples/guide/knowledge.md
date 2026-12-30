Put files, pages and texts together, and your chats and flows find the answers in them. Each answer says which document it used.

## Try it

- Open the form [Search in documents]({{form:search}}), choose **Publish**, and ask how many days of holiday a person has. It needs no AI provider.
- Open [Knowledge]({{screen:/knowledge}}) and then *Help for customers*. It has two texts and a PDF file. In **Try a question**, write `broken lamp` to see what the search finds, and in which page.
- When an [AI provider]({{page:ai_providers}}) is connected, open the chat [Answers from documents]({{chat:documents}}) and ask what the warranty does not cover. The answer has the names of the documents below it.

## Create a collection

Open [Knowledge]({{screen:/knowledge}}) and choose **New collection**. In **What they are about**, say it in one sentence: the AI reads it to know when to search there. Then add the documents:

| What | Good to know |
|---|---|
| **Files** | PDF, Word, HTML, Markdown, CSV and text. A new one also goes to the [files]({{page:files}}) of the project |
| **Pages** | The [pages]({{page:pages_doc}}) of this project. When somebody changes one, the search changes too |
| **Text** | You write or paste it here |

Blackboex reads each document in the background, and the list shows when it is ready. When one cannot be read, it says why. A scanned PDF is only an image, so it has no text to find.

Titles help: the search shows the section of each piece, and a title counts more than the text below it.

## Two ways to search

- **By words** always works, with nothing to connect. It finds names, codes and numbers. Choose the language of the documents, so that "refunds" also finds "refund".
- **By words and meaning** also finds the same idea in other words: "money back" finds "refund". It needs an integration whose provider has it, and the name of a model. The provider receives the text of the documents once, and then each question.

When the provider does not answer, the search by words still does.

> [!TIP]
> Languages without spaces between the words, such as Chinese, Japanese and Thai, need the search by meaning.

## Use it

- *In a chat:* start from **Answers from documents**, and change its documents.
- *With an agent:* turn the collection on in the tools of [the AI step]({{page:flow_ai}}). It searches when it needs to, and again with other words.
- *In a flow:* the step [Documents]({{page:flow_steps}}) always searches, and gives the best pieces to the next step.

A piece looks like this:

```json
{
  "document": "Delivery",
  "section": "Prices",
  "text": "Delivery costs 6 euros, and it is free for orders of more than 80 euros.",
  "source": "[doc:1a2b3c4d]"
}
```

In a chat, the AI writes the `source` after what it takes from a document, and people see a number and the name of the document in its place.

> [!IMPORTANT]
> People who write in a public chat can ask about everything that is in its documents. Keep what is only for the team in another collection.
