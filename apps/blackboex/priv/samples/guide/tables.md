A table keeps data of the project: customers, orders, requests, questions and answers. You see and edit every row, and flows, AI and APIs use the same ones.

## Try it

Open [Tables]({{screen:/tables}}). Each form and chat of this project came with its table. Open Orders, and change the status of A-1001. The chat [Where is my order]({{chat:orders}}) now gives the new answer.

## Create one

Choose **New table**, and start from one of the suggestions or from your own columns. The list shows the last rows of each table, and the menu of a card has **Rename** and **Delete**. In **What it keeps**, write what the table is for: the AI reads it to know when to use it.

| Type | For |
|---|---|
| `text` | Names, emails, codes |
| `long_text` | Messages and notes |
| `number` | Amounts and quantities |
| `boolean` | Yes or no |
| `date` | A day |
| `datetime` | A day and a time, in UTC |
| `choice` | One of the options that you write |
| `file` | A photo, a PDF or another [file]({{page:files}}) |
| `json` | Anything with a structure |

A column can be required, and can refuse repeated values. You can change the columns later. When a row does not fit the change, nothing changes and you see how many rows are the problem.

## Work with rows

Search in every column, filter with **Add condition**, and edit a row with a click. **Import** reads a CSV file, all or nothing, and the names of its columns can be the ones that you see. **Export** writes the rows that the screen shows, with the search, the conditions and the order. A CSV has only the names of the files, so a table with a file that is required cannot be filled by **Import**.

## Who uses it

### Flows

The [Table step]({{page:flow_steps}}) finds, adds, changes and deletes rows. In a table, **Use it** starts a flow that already has this step.

### AI

A table can be a tool of [the AI step]({{page:flow_ai}}). You choose what it can do there.

### APIs and playgrounds

The code of an API, or of a [playground]({{page:playgrounds}}), uses the table by its name in the address, such as `customers`:

```elixir
table_find("customers", %{"plan" => "paid"}, sort: "name", limit: 20)
table_get("customers", id)
table_insert("customers", %{"name" => "Ana"})
table_update("customers", id, %{"plan" => "paid"})
table_delete("customers", id)
```

In the tests of an API every table starts empty, so a test never touches your data. A playground works with the real rows.
