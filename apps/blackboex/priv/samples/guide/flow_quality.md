You change the instructions of an AI, or choose another model. Is it better now? One try does not say it. With tests of quality, you write once what a good answer has, and Blackboex tries all the cases again on each version.

Open a flow and choose **Quality**.

## Try it

[Lead Scoring]({{flow:lead_scoring}}) has three cases, and one of them is not good.

1. Open it and choose **Quality**. Open the case "Budget of exactly 1000": the score is 50, and it should be 100.
2. Go back to the flow, open the step Score Lead, and change `> 1000` to `>= 1000`. Save.
3. Choose **Quality** again, and then run the 3 cases.
4. The case is now marked **Better**, and the score is 3 of 3.

[Support Assistant]({{flow:support_assistant}}) has cases for an AI. They need an [AI provider]({{page:ai_providers}}).

## Write a case

A case has three parts:

| Part | What it is |
|---|---|
| **It receives** | The input of the flow |
| **A good answer** | What to look for in the answer |
| **Outside** | What each service, table or person answers |

The easy way is to take one that happened: open a run in **History** and choose **Make a test**. The input and what each service answered are already there.

When you accept a flow that the AI made or changed, the examples that it passed are already here as cases. When you change a rule on purpose, a case of the old rule fails: correct it, or delete it.

> [!TIP]
> When somebody complains about an answer, make a test from that run before you change the flow. It will never come back without you knowing.

## What to look for

| Check | Example |
|---|---|
| **Has a text** | `reply` has "sorry". Capital letters do not matter. It can also be "does not have" or "is exactly" |
| **Has a number** | `order.total` is at least 10 |
| **Goes through a step** | The flow goes through Refund, or the AI uses the tool Find order |
| **An AI confirms** | "It is kind, and does not promise a date" |

Without a field, a check is of all the answer. `order.total` is the field `total` inside `order`, and `items.0` is the first of a list.

Use a rule when a rule is enough: it costs nothing and never changes its mind. Leave the tone and the meaning for the AI, one idea in each check. It says yes or no, and why.

## Nothing really happens

In a test, only the AI of the flow is really called. An HTTP Request, a row in a table, an approval, another flow and a tool that acts outside give the answer that is in the case, and a delay does not wait. When an answer is missing, the case says which step needs it.

Reading is real: the AI still searches in the documents and in the tables of the project as they are now.

## Compare

- **Better** and **Worse** compare each case with the run before.
- Each bar is one run. Click it to see that one again.
- Choose an older version of the flow before you run, to know how it was.
- The cost of the AI is in each run, and counts for the [limit]({{page:ai_spending}}) of the flow.

A flow can have 50 cases. The runs stay for as long as the project keeps them, and the cases always stay.
