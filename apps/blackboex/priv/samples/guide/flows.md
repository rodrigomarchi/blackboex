A flow is a list of steps that you can see. Each step does one thing and gives its result to the next one.

## Try it

1. Open [Hello World]({{flow:hello_world}}). It receives a contact and prepares an email or a phone message.
2. Choose **Run**. The fields of its Start step are there, with an example. Change what you want, and choose **Run** again.
3. Open **Run** once more: what you wrote is still there. Clear the email, and it takes the other branch.
4. Open **History** to see the path of each run.

## Create one

Open [Flows]({{screen:/flows}}) and choose **New flow**. There are four ways to start:

- **Describe it**: say what you need, and AI draws the first version.
- **Empty flow**: a blank canvas.
- **From a file**: a flow that [somebody copied]({{page:flow_copies}}).
- One that already works: they are the [examples]({{page:examples}}) of this project, by subject.

The list shows a drawing of each flow and its last runs. Each bar is a run: choose it to see what happened. In the menu of a card, **Rename**, **Copy**, **Move to a project** and **Delete**.

In the editor:

- Click a step in the bar on the left, and it goes after the selected one, or after the last one, already connected. Or drag it to where you want, and connect it.
- Click a step to change its settings.
- **Save** keeps the flow. Each save is a version that you can go back to. With a change that is not saved, **Run** and **Activate** save it first.
- **Agent** opens the chat where the AI builds or changes the flow for you.
- The name opens a search, to go to another flow without the list. Every kind of thing has it.
- In the menu **More**, **Copy** makes another one like it, here, in another project or [in a file]({{page:flow_copies}}), and **See as JSON** shows the whole flow as text.

A step can have many steps after it, and they run at the same time. It can also have many before it: connect all of them to the same step, and it runs once, after the ones that run. So nothing has to be repeated in each branch. See [Quote an Order]({{flow:order_quote}}), and [what a step receives]({{page:flow_data}}) then.

## What starts a flow

| What | How |
|---|---|
| You | **Run**, in the editor |
| People | A [form]({{page:forms}}) or a [chat]({{page:chats}}) |
| The clock | A [schedule]({{page:schedules}}) |
| Another system | Its [webhook]({{page:flow_webhooks}}) |
| Another flow | The Sub-Flow step, the AI step, or a failure |

**Automation** has the form, the chat and the schedules of the flow in one place.

A new flow is a draft. Choose **Activate** to let the clock, webhooks and people start it, and **Pause**, in the menu **More**, to stop them. What you save in an active flow works at once, so it is only saved when it can run.

## What you can count on

- *Nothing is lost in a restart.* Each finished step is saved. When the server comes back, the flow continues from there. The step that was running starts again, so a call to another system can happen twice.
- *It can wait for days.* A flow that waits for a person or an event uses nothing.
- *It retries.* An HTTP Request that fails for a moment is tried again.
- *It can undo.* When a flow fails, the steps that know how to undo what they did are reverted, the last one first. See [Saga / Distributed Transaction with Compensation]({{flow:saga_compensation}}).

## Keep reading

- [Every step of a flow]({{page:flow_steps}})
- [Data inside a flow]({{page:flow_data}})
- [Find and repair problems]({{page:flow_repair}})
- [Test the answers of a flow]({{page:flow_quality}})
- [Copy a flow, or send it to another project]({{page:flow_copies}})
