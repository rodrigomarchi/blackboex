# Tests with a real AI provider

The script to try, in the browser, everything that calls a model. The provider is DeepSeek.
What came before is in [`llm-fixes.md`](llm-fixes.md).

**Status: waiting for the key. No test starts before the owner of the key releases it.**

## Rules

1. **One front at a time, in this order.** The next one starts only when the one before is closed.
2. **A problem stops the line.** Find the cause, write the test that fails, fix it, run `make test` and
   `make lint`, commit, and try the same case again in the browser. What we learn goes to **Learned**, and we look
   for the same problem in the fronts that come next and in the ones that are closed.
3. **A test of the code never calls the real provider.** When an answer shows a new problem, copy its form
   to a fixture, without private data.
4. **Is it our problem or the model's?** Try the same case once more. When the model is wrong but we accept it,
   hide it or explain it badly, it is ours. When only the quality of the text is poor, write it down and go on.
5. **The key** is for this test only, and its owner types it in the screen. Nobody reads it, writes it in a
   file or pastes it in a chat. At the end, its owner revokes it.
6. **The money.** The project has a limit of $5 in a month, and the account of DeepSeek has its own. Stop
   and ask before raising one. Nothing is repeated only to see it again.

## Where

- Local server, `http://localhost:4010`, project **DeepSeek tests**, made only for this.
- Models: `deepseek-v4-pro` to build (fronts 1 to 4), and `deepseek-flash` for the AI step, which is cheaper and
  reads images. Front 0 tries both.

| Model | Input, 1M tokens | Output, 1M tokens | Reads |
|---|---|---|---|
| `deepseek-v4-pro` | $0.66 | $1.98 | Text |
| `deepseek-flash` | $0.15 | $0.60 | Text and images |

DeepSeek charges more in its busy hours, and our record uses the normal price. Its panel is right about the bill.

## What to look at in every case

- **While it works:** the text arrives in pieces, the screen says what happens, **Stop** works, and a reload of the
  page does not lose it.
- **The result:** it does what was asked, it runs, and nothing changed before **Accept**.
- **The numbers:** the call is in **AI spending**, with tokens and cost, in the right place.
- **What nobody sees:** no error in the log of the server or in the console of the browser.
- **The repairs:** how many times our checks sent the work back to the model, and why.

## 0. The connection

- [ ] 0.1 **Test** with `deepseek-v4-pro`: text, tool and fields
- [ ] 0.2 **Test** with `deepseek-flash`
- [ ] 0.3 The calls are in **AI spending**, and the cost agrees with the prices above

## 1. Flow

- [ ] 1.1 **Describe it**: receive an order, check the total, and answer with a discount or not.
      Accept it, run it with two inputs, and activate it
- [ ] 1.2 Change it in the chat: one new step, and the others stay as they were
- [ ] 1.3 Ask a question in the chat. It explains, and proposes no change
- [ ] 1.4 Reject a proposal. The flow stays the same
- [ ] 1.5 **Plan first**, with a flow that has a condition, a table and an approval. Edit the plan before
      **Approve**, and see that the flow follows the edited plan
- [ ] 1.6 Stop in the middle, then reload in the middle of another one
- [ ] 1.7 **Fix with AI** in a run that failed. Test the repair with the input that failed, then accept

## 2. API

- [ ] 2.1 **Describe it**: a calculator of freight with rules. See plan, files, compile, tests and docs
- [ ] 2.2 Call it in **Run** with good and bad inputs, publish it, and call it from outside with a key
- [ ] 2.3 Change one rule in the chat. Only the files that need it change, and the tests agree
- [ ] 2.4 Ask a question in the chat
- [ ] 2.5 **Plan first**, with a large change in more than one file
- [ ] 2.6 Something that our sandbox does not allow, such as reading a file of the server. It must refuse or find
      another way, and never run it
- [ ] 2.7 Stop in the middle. A partial result says that it is partial

## 3. Page

- [ ] 3.1 **Describe it**: a guide with a table, code and a diagram. See that they show well
- [ ] 3.2 Change one section of a long page. The rest stays the same, to the end
- [ ] 3.3 Ask a question in the chat
- [ ] 3.4 **Plan first**

## 4. Playground

- [ ] 4.1 **Describe it**: a report from a list of sales. Run it
- [ ] 4.2 Change it, then give it an error to repair
- [ ] 4.3 Code that calls the API of front 2 and the flow of front 1
- [ ] 4.4 Something that the sandbox does not allow
- [ ] 4.5 **Plan first**

## 5. The AI step

Change the model to `deepseek-flash`.

- [ ] 5.1 A text, with the answer in the next step
- [ ] 5.2 Fields: text, number, yes or no, and a list. The next condition reads one
- [ ] 5.3 Tools: the API of front 2, a flow, and a table to find rows. See each turn in **History**
- [ ] 5.4 A tool with **Ask a person first**: approve one, and refuse another with a note
- [ ] 5.5 Tools and fields in the same step
- [ ] 5.6 An image. Then a PDF, which DeepSeek does not read: the error must be clear
- [ ] 5.7 **Maximum Turns** at 1, with a task that needs more
- [ ] 5.8 Restart the server in the middle of a step with tools. It continues from the last turn that ended
- [ ] 5.9 The templates **Support Assistant** and **Invoice Reader**

## 6. Chats and forms

- [ ] 6.1 The five ways to start a chat: publish each one and write to it
- [ ] 6.2 A conversation of six messages. It remembers the first one
- [ ] 6.3 The answer appears while the AI writes it, also with the chat inside another site
- [ ] 6.4 Send an image
- [ ] 6.5 Try to trick the AI: its instructions, the data of another person, an action that it does not have
- [ ] 6.6 A form that starts a flow with AI

## 7. Documents

DeepSeek has no search by meaning, so this front is only by words.

- [ ] 7.1 The screen of a collection does not offer DeepSeek for the search by meaning, or says why it cannot
- [ ] 7.2 A question whose answer is in a document: the answer is right and has its source
- [ ] 7.3 A question whose answer is in none: the AI says that it does not know
- [ ] 7.4 The AI searches again with other words when the first search finds nothing

The search by meaning waits for a provider that has it.

## 8. Tests of quality

- [ ] 8.1 Three cases for the flow of front 5, with **An AI confirms**. One must fail
- [ ] 8.2 **Make a test** from a run in **History**
- [ ] 8.3 Change the instructions and run again. **Better** and **Worse** are right
- [ ] 8.4 Nothing outside is really called, and the cost is in the run

## 9. Spending, limits and failures

- [ ] 9.1 The total agrees with the panel of DeepSeek, except for the busy hours
- [ ] 9.2 The limit of a flow: it stops, and the message says why
- [ ] 9.3 The limit of the project: the chat of an editor, a flow and a public chat each say the right thing
- [ ] 9.4 A wrong key, in a second integration. The owner of the real key does not touch the first one
- [ ] 9.5 A model that does not exist
- [ ] 9.6 The connection ends in the middle of an answer
- [ ] 9.7 Three runs at the same time

## Results

One line for each case. Tokens are input / output.

| Case | Model | Result | Repairs | Tokens | Cost | Time | Problem |
|---|---|---|---|---|---|---|---|

## Problems

| # | Case | Problem | Cause | Commit |
|---|---|---|---|---|

## Learned

Nothing yet.
