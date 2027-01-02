Photos, PDF and documents of the project are in one place: what people send in a [form]({{page:forms}}) or a [chat]({{page:chats}}), what other systems send to a flow, and what you add by hand.

## Try it

- Open [Files]({{screen:/files}}). The receipt of a taxi came with the table Expenses. Click it to see what uses it.
- Open the form [Expense receipts]({{form:expense}}), choose **Publish**, and send a photo from your phone. The photo appears in the table and here.
- When an [AI provider]({{page:ai_providers}}) is connected, download `invoice.pdf` from [Files]({{screen:/files}}). Then open [Invoice Reader]({{flow:invoice_reader}}), choose **Run**, and send it. The AI gives you the supplier, the number and the total.

## Where a file can come from

| From | How |
|---|---|
| A form | A field of the type **File** in the Start step |
| A chat | Turn on **People can send files, such as photos and PDF** |
| Another system | A [webhook]({{page:flow_webhooks}}) with a form, instead of JSON |
| An address | The HTTP step. An answer that is an image, a PDF or another file is saved here |
| You | Drop it in [Files]({{screen:/files}}), in a row of a [table]({{page:tables}}), or when you run a flow by hand |

## What a flow can do with it

- *Read it:* [the AI step]({{page:flow_ai}}) reads images, PDF files and texts.
- *Search it:* a [collection of documents]({{page:knowledge}}) finds what a PDF or a Word file says.
- *Keep it:* a table has a column of the type `file`.
- *Send it:* the HTTP step sends a file alone or inside a form.
- *Share it:* `{{input.receipt.link}}` in a text is an address that anyone can open, for 7 days.

Inside a flow, a file is its name, its type and its size, and never the content:

```json
{"file_id": "…", "name": "receipt.png", "type": "image/png", "size": 24821}
```

## Who can open it

Only people of the project. To show one to somebody else, open it here and choose for how long its address works. **Stop** closes the address at once.

## When it goes away

A file stays while a run in the history, a row of a table or a collection of documents has it. When nothing uses it, it goes away by itself after a day. The ones that you add in this screen stay until somebody deletes them, and **Keep it, also when nothing uses it** does the same for any other.

The bar **Space** says how much the files of the project take. Who installs Blackboex [chooses the limits]({{page:self_hosting}}).
