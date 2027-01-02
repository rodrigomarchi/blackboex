# Tests in the browser

The script to try, as a person, everything around the AI: flows, forms, chats, webhooks, calls to the outside, schedules
and the rest. The tests of the AI are in [`llm-real-tests.md`](llm-real-tests.md).

**Status: started on 2027-01-02. Front 1 is done, front 2 is next.**

## Rules

1. One front at a time. A problem stops the line: find the cause, write the test that fails, fix it, and try again.
2. Everything is made by hand in the screens, in the project **Browser tests**, and not by a script. `curl` plays the other systems.
3. Calls to the outside go to public services that repeat what they get, with data that we invented.
4. Look at the same things in each case: what the person reads, what the history says, a reload, and an input that is wrong.
5. AI only where it is what we test, one call at a time.

## 1. A flow by hand

- [x] 1.1 Create a project and an empty flow. Add, connect, configure, move and delete steps. Save, reload
- [x] 1.2 Start with fields and rules, code, a condition with two branches that join, and End with chosen fields
- [x] 1.3 Run it with a good input, and with ones that break each rule. Read the history
- [x] 1.4 Save something that is not valid. Leave the page without saving
- [x] 1.5 Versions: see, compare, go back. Activate and deactivate

## 2. Calls to the outside

- [ ] 2.1 GET and POST with headers, a body and variables. An env var as the token, hidden in the history
- [ ] 2.2 Errors: 404, 500 with new tries, an address that does not exist, one that is too slow, one that redirects
- [ ] 2.3 An address of our own network is refused
- [ ] 2.4 An image or a PDF as the answer goes to Files
- [ ] 2.5 **Undo URL** when a later step fails

## 3. Webhooks

- [ ] 3.1 Call a flow from outside: right, without a secret, wrong secret, not active, bad input, bad JSON
- [ ] 3.2 A signature as GitHub and as Stripe do. Headers and query inside the flow
- [ ] 3.3 Asynchronous: 202, and ask `status_url` until it ends
- [ ] 3.4 Webhook Wait: `resume_url`, twice, late, and after the time ends
- [ ] 3.5 Send a file. Change the secret

## 4. Tables and files

- [ ] 4.1 Create a table, add, edit, filter and sort rows, import and export CSV
- [ ] 4.2 A flow that finds, adds, changes and deletes rows
- [ ] 4.3 Files: send, open, delete one that is in use

## 5. Forms

- [ ] 5.1 A form from each starting point, published, answered without an account
- [ ] 5.2 A form of our own flow, with each type of field. Each rule says what is wrong next to its field
- [ ] 5.3 The result on the page, one that takes time, one that waits for a person, and one that fails
- [ ] 5.4 Inside another site, and on a small screen. Close it while somebody writes

## 6. Chats

- [ ] 6.1 A chat with a flow that has no AI
- [ ] 6.2 A flow that fails, one that is slow, and two messages at the same time
- [ ] 6.3 Inside another site, as a button. On a small screen

## 7. People and time

- [ ] 7.1 Approvals: approve, reject with a note, late, and a person without an account with a link
- [ ] 7.2 Schedules: each way to repeat, next runs, run now, pause. A flow for failures
- [ ] 7.3 Sub-flow, For Each, Delay, Debug and Fail

## 8. The rest

- [ ] 8.1 Env vars, keys of API, members and roles, activity
- [ ] 8.2 Copy a flow to another project, export and import
- [ ] 8.3 Usage shows what we did, and the overview too

## Problems

| # | Case | Problem | Cause | Commit |
|---|---|---|---|---|
| 1 | 1.1 | An empty flow did not say where to begin, new steps were put one over the other and without a name | The editor only knew how to drag | 543990aa |
| 2 | 1.1 | The type of a field did not change. The same in the tester of APIs | `phx-change` outside of a form sends nothing. The tests called the event, and not the control | 543990aa |
| 3 | 1.1 | What was written in a step went to another one | The canvas selects before the field loses the focus | 543990aa |
| 4 | 1.1 | Changes in the panel, in the branches and of the layout did not count as unsaved, and Run used the old version | Only the movements of the canvas were counted | 543990aa |
| 5 | 1.1 | The flow was cut on the screen, and the button to fit it was wrong | The zoom is around the middle, and we counted from the corner | 543990aa |
| 6 | 1.1 | Cmd+Z did nothing in the editors of code | The editor had no history | 543990aa |
| 7 | 1.2 | Words of who programs in the panel, times in milliseconds, hidden rules of fields | Written for the definition, and not for the person | 543990aa |
| 8 | 1.2 | A delay of more than one minute was cut in silence | A maximum that no screen showed | 543990aa |
| 9 | 1.2 | Settings that did nothing | Left from old versions | 543990aa |
| 10 | 1.2 | Renaming a field of the answer lost its value | Two lists that did not follow each other | 543990aa |
| 11 | 1.3 | Errors such as `must be <= 100` and `must be a float, got string` | Only forms had good texts. Now the validator has them | 543990aa |
| 12 | 1.3 | Steps with the name n1, and a skipped step with 0ms | Fell back to the id | 543990aa |
| 13 | 1.3 | The link of an execution opened without its data on the canvas | The canvas loads after the page and missed the event | 543990aa |
| 14 | 1.3 | A code step without code gave nothing to the next one | Empty code is valid Elixir | 543990aa |
| 15 | 1.4 | The error said `node n2: missing required field`, and stayed after the right save | Text for the AI, shown to people | 543990aa |
| 16 | 1.4 | The buttons moved under the mouse when a field lost the focus | Their labels changed with the state | 543990aa |

## Learned

- A test that sends an event to the server does not prove that the control works. Use the form that the person uses
- A hook that loads its code later misses what the server pushed on mount. It must say when it is ready
- A label that changes with the state can move the button that the person is about to click
- The canvas has no undo. Each save is a version, and going back is one click: that is enough for now
- The input of a run is JSON. A form with the fields of the flow would be better: look at it with front 5
