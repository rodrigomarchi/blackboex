The editors of APIs, flows, playgrounds and pages have a chat. You say what you want, and the AI does it in front of you. It needs a [connected provider]({{page:ai_providers}}).

## Try it

1. Open [Hello World]({{flow:hello_world}}) and choose **Agent**.
2. Write: *When the contact has both an email and a phone, prepare both messages.*
3. The editor shows the flow as it would be. Look at the steps, and choose **Accept** or **Reject**.

## Nothing changes before you accept

What the AI makes is a proposal. You see it in the editor, with what changes, you can still edit it, and until you accept, what runs is what was there before.

Before it shows you a change, the AI checks its own work and corrects it: an API must compile and give the right answers, a flow must run and give the right answers, and the code of a playground must be allowed, and run without an error when it uses nothing from outside.

For an API, the AI first writes examples from your request: what comes in, and what must come out. They are the tests of the API, and the AI that writes the code cannot change them. The chat shows them, and also what your request did not say and the AI decided. Read that part: it is where a result can be different from what you wanted.

For a flow, the examples come after the steps. **See changes** shows the ones that passed: what comes in, what each service answers and what must come out. When you accept, they stay as [tests of quality]({{page:flow_quality}}), and you can run them again after each change.

When it cannot finish an API, you get a partial result: code that compiles, and the reason why it stopped. Review it with care, or ask the AI to continue.

## Ask for a plan

For something large, turn on **Plan first**. The AI writes what the result will do, and what your request did not say. Nothing is made yet.

Read it, and use **Change it** to correct the text: a limit, a name, a step that is missing. Then choose **Approve**. The AI follows the plan as you left it. The plan waits for you if you close the page.

## Ask well

- Say the result, not each step: *Warn the team when an order is late*.
- Give an example of what comes in and what goes out.
- You can also only ask something, such as "why does it cost 14?". The AI answers, and nothing changes.
- Ask for one change at a time. The chat remembers what came before.
- To change to another subject, start a new chat.

## When something fails

The chat says why: the key, the credit, a limit, or a provider that is down. Content with more than 200,000 characters is too long for the AI: divide it.

In the history of a flow, **Fix with AI** gives the error to the AI, and lets you test the repair before you accept it. See [Find and repair problems]({{page:flow_repair}}).
