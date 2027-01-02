# Tests in the browser

The script to try, as a person, everything around the AI: flows, forms, chats, webhooks, calls to the outside, schedules
and the rest. The tests of the AI are in [`llm-real-tests.md`](llm-real-tests.md).

**Status: started on 2027-01-02. All the fronts are done.**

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

- [x] 2.1 GET and POST with headers, a body and variables. An env var as the token, hidden in the history
- [x] 2.2 Errors: 404, 500 with new tries, an address that does not exist, one that is too slow, one that redirects
- [x] 2.3 An address of our own network is refused
- [x] 2.4 An image or a PDF as the answer goes to Files
- [x] 2.5 **Undo URL** when a later step fails

## 3. Webhooks

- [x] 3.1 Call a flow from outside: right, without a secret, wrong secret, not active, bad input, bad JSON
- [x] 3.2 A signature as GitHub and as Stripe do. Headers and query inside the flow
- [x] 3.3 Asynchronous: 202, and ask `status_url` until it ends
- [x] 3.4 Webhook Wait: `resume_url`, twice, late, and after the time ends
- [x] 3.5 Send a file. Change the secret

## 4. Tables and files

- [x] 4.1 Create a table, add, edit, filter and sort rows, import and export CSV
- [x] 4.2 A flow that finds, adds, changes and deletes rows
- [x] 4.3 Files: send, open, delete one that is in use

## 5. Forms

- [x] 5.1 A form from each starting point, published, answered without an account
- [x] 5.2 A form of our own flow, with each type of field. Each rule says what is wrong next to its field
- [x] 5.3 The result on the page, one that takes time, one that waits for a person, and one that fails
- [x] 5.4 Inside another site, and on a small screen. Close it while somebody writes

## 6. Chats

- [x] 6.1 A chat with a flow that has no AI
- [x] 6.2 A flow that fails, one that is slow, and two messages at the same time
- [x] 6.3 Inside another site, as a button. On a small screen

## 7. People and time

- [x] 7.1 Approvals: approve, reject with a note, late, and a person without an account with a link
- [x] 7.2 Schedules: each way to repeat, next runs, run now, pause. A flow for failures
- [x] 7.3 Sub-flow, For Each, Delay, Debug and Fail

## 8. The rest

- [x] 8.1 Env vars, keys of API, members and roles, activity. A key was not created by hand: only the automated tests do it
- [x] 8.2 Copy a flow to another project, export and import. The download of the file was not done by hand
- [x] 8.4 Dialogs of the browser that are left: the image and the link of a page, and the answer of the agent over a flow that is not saved. The question when the tab closes stays, because only the browser can ask it
- [x] 8.3 Usage shows what we did, and the overview too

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
| 17 | 2.1 | Headers had no field on the screen | Only the AI could write them | d5725aaa |
| 18 | 2.1 | A JSON body went without its content type, and quotes or lines in a value broke it | The values were put in the text as they were | d5725aaa |
| 19 | 2.1 | **The history showed the token that the other system sent back**, and so did the prompt of the AI and the output of a playground | The function that hides it existed, and nobody called it | d5725aaa |
| 20 | 2.1 | The selected step was behind the panel, and a small flow was shown at 155% | The canvas did not follow its new size | d5725aaa |
| 21 | 2.1 | An error stayed on the screen after the env var was created | A message that only repeated what the field says | d5725aaa |
| 22 | 2.1 | JSON with `{{input.x}}` was marked as an error | The checker knew only pure JSON | d5725aaa |
| 23 | 2.1 | Errors such as `{:missing_env, "X"}` | Elixir terms shown to people | d5725aaa |
| 24 | 2.2 | An error did not say what the other system answered, how many times it tried or how long it took | Nobody saved it | d5725aaa |
| 25 | 2.2 | A 204 was an error | Only 200 and 201 were a success | d5725aaa |
| 26 | 2.2 | The run before stayed on the canvas during the new one | The canvas changed only at the end | d5725aaa |
| 27 | 2.3 | **A flow could call the private network of the server.** A playground could too, in IPv6 or in another port | The check was only in the playground, and only for IPv4 | d5725aaa |
| 28 | 2.4 | The headers of an answer were lists, and a file had the name of the redirect | The format of the library, and the address before the redirect | d5725aaa |
| 29 | 2.5 | The undo had no authentication, could not use the answer, and failed in silence | Made for a demonstration and never used for real | d5725aaa |
| 30 | 2.5 | A new step stayed alone when the selected one already went somewhere | Only free exits counted | d5725aaa |
| 31 | 2.5 | A new Fail step said only "Error:" | Its text used a field that no flow has | d5725aaa |
| 32 | 3.1 | Bad JSON, a body that is too large and a GET answered a page of HTML | The errors of the framework, before our code | edd556d8 |
| 33 | 3.1 | JSON without its header, or a list, said "customer is required" | The body was read as a form, or put in a field that nobody asked for | edd556d8 |
| 34 | 3.1 | A number in a simple form was refused as a text | Only forms with files got the types of the fields | edd556d8 |
| 35 | 3.1 | A flow that answers at once said 202 to an input that is wrong | Only the first step checked it | edd556d8 |
| 36 | 3.4 | **A flow could not tell another system where to answer**, and who started one that answers at once never got the address | Only the answer of the first call had it, and without the host | edd556d8 |
| 37 | 3.4 | Our own example sent an address that we invented, so nobody could approve | There was no real one to send | edd556d8 |
| 38 | 3.4 | A run that waits did not say for what, until when, or how to continue it | The history showed only "Waiting" | edd556d8 |
| 39 | 3.4 | Opening Automation left an old run on the canvas | Only Run closed it | edd556d8 |
| 40 | 3.4 | The icons of the steps were not the same in the list and on the canvas, and a name could write HTML on the canvas | Two catalogs of icons, and a name without escape | edd556d8 |
| 41 | 3.5 | Four questions, such as the one of a new secret, were dialogs of the browser | Older than our own dialog | edd556d8 |
| 42 | 4.1 | A CSV with the names that the screen shows was refused, the same error came once per row, and its number was not the line of the spreadsheet | The names were only the ones of the code | b403fc22 |
| 43 | 4.1 | Export gave all the rows, and not the ones of the search | It did not read the address of the screen | b403fc22 |
| 44 | 4.1 | A new column and a new row did not get the focus, and 195 was shown as 195.0 | Nobody typed a whole table by hand | b403fc22 |
| 45 | 4.2 | A new step did not open its panel, a closed panel did not open again, and panels stayed one over the other | The canvas and the server each had their own idea of what is selected | b403fc22 |
| 46 | 4.2 | **After the first step, nothing could use what started the flow** without a step of code | `input` is only the result of the step before | b403fc22 |
| 47 | 4.2 | Errors said "filter" and the screen says "condition". The icon of an error was red on red | Name of the definition, and a color for another background | b403fc22 |
| 48 | 4.3 | **A row whose file was deleted could not change any more** | Each save checked all the files again, also the ones that did not change | b403fc22 |
| 49 | 4.3 | An address or a file that is not there was "Not Found" on an empty page | The default of the framework | b403fc22 |
| 50 | 4.2 | The canvas stayed moved after a panel closed, and the first step went behind the bar | We moved it to show the step, and never moved it back | b403fc22 |
| 51 | - | **Searching documents by meaning did not work with any provider** | The time limit and the retries of every call are options that ReqLLM does not accept for embeddings. The unit test removed them to pass | b403fc22 |
| 52 | 1.1 | The input of Run, of the tests of quality and of the schedules was JSON, and was lost after each run | Made before the forms had fields | fa24b548 |
| 53 | 5.1 | An event accepted 0 or 1.5 people | The field was any number | fa24b548 |
| 54 | 5.1 | The address went out of sight after Publish, at the end of a long page | It was only at the top | fa24b548 |
| 55 | 5.2 | The errors came in stages: bad JSON or a wrong file hid all the others | Each check stopped at the first problem | fa24b548 |
| 56 | 5.2 | An error in one item of a list, or in files, said only "Check the fields above" | The error had the address of the item, which no field has | fa24b548 |
| 57 | 5.2 | An optional choice could not be cleared | A radio button never goes back to nothing | fa24b548 |
| 58 | 5.3 | Lists were shown to people as JSON | Only the first level had a design | fa24b548 |
| 59 | 5.3 | After a failure, and when the form closed, what the person wrote was lost | The page with the message took the place of the form | fa24b548 |
| 60 | 5.4 | A site that is not in the list showed nothing, and nobody knew why | The script hid every error | fa24b548 |
| 61 | 5.4 | A dark form in a light site | There was only one look | fa24b548 |
| 62 | 5.4 | On an iPhone, the page would zoom in on each field (found in the code, not on a device) | Safari does it when the text is smaller than 16 pixels | fa24b548 |
| 63 | 6.1 | Without a chat or a form, the list did not say how to make one from a flow that we have | Only the button New showed it, and an empty list has no button | 0cc9565a |
| 64 | 6.1 | A chat could start from a flow that can never answer one, and we only knew at Publish | All the flows were offered | 0cc9565a |
| 65 | 6.2 | When the chat closed, the message that a person was writing was lost | The sentence "It is closed" took the place of the field | 0cc9565a |
| 66 | 6.3 | The button in another site had the color of the dark look | The colors for other sites are a copy, and it had only one look | 0cc9565a |
| 67 | 7.1 | The error of a field had its internal name, such as `expires_in_hours` | The checks are written for the model too, and nobody translated the names | 170eb612 |
| 68 | 7.1 | The lists of flows to send a link, to run after a failure and to make a chat had flows that can never do it | They had all the flows | 170eb612 |
| 69 | 7.1 | Who loaded the page again while a person decided saw an empty form, and never the answer | Only the open page knew the run | 170eb612 |
| 70 | 7.1 | Dates in a result were as computers write them | Only the history had a design for them | 170eb612 |
| 71 | 7.2 | A day that never comes, such as 30 February, was "not a cron expression" | One message for two problems | 170eb612 |
| 72 | 7.2 | A run of 15 minutes took "900.6s" | Four functions did the same, and two knew minutes | 170eb612 |
| 73 | 7.3 | The errors of Sub-Flow, For Each and Condition had internal names, and did not say which item or which flow | They were written for who made the step | 170eb612 |
| 74 | 7.3 | There was no way from a run to the run of the flow inside it | The history did not show that one started the other | 170eb612 |
| 75 | 7.3 | Write in a step, then Activate: the version before was the active one | The page knew about the change only after the canvas said it, and the click came first | 170eb612 |
| 76 | 7.3 | An active flow was saved with code that cannot run, and broke for everybody | Only Activate checked it | 170eb612 |
| 77 | 7.3 | The list of For Each and the values of a Sub-Flow did not say what to write, nor which ones are needed | The panel had only the names of the fields | 170eb612 |
| 78 | 8.1 | A dialog opened without the focus: what was typed was lost, and Tab went to the page behind | The dialogs did not take the focus nor keep it | 0c258247 |
| 79 | 8.1 | Nothing said which flows, APIs and playgrounds read an env var, not even before deleting it | The screen only knew the names | 0c258247 |
| 80 | 8.1 | The browser could keep the value of an env var and suggest it later | The field did not turn it off | 0c258247 |
| 81 | 8.1 | Removing an owner of the organization from a project said that they lose the access, and the screen did not say how to bring a person | The text did not look at the role in the organization | 0c258247 |
| 82 | 8.2 | A copy of a flow did not say that the other project needs the env vars read in code | It looked for `{{env.NAME}}`, and not for `env["NAME"]` | 0c258247 |
| 83 | 8.3 | A long error made the overview wider than the screen | The column of a grid grows with its content | 0c258247 |
| 84 | 8.3 | One failure appeared twice in the overview: the flow, and the flow that called it | The list had every run that failed | 0c258247 |
| 85 | 8.3 | The times of Usage were of hours for a flow with an approval | They counted the time waiting for a person or an event | 0c258247 |
| 86 | 8.4 | The link and the image of a page, leaving without saving, and the answer of the agent over changes used dialogs of the browser, which stop the whole page. An address such as `example.com` became a broken link | `window.prompt` and `window.confirm`, and nobody read the address | 0c258247 |
| 87 | 8.4 | The bar that formats a text went away when the page was saved, and did not come back with another text selected | The server draws again the part of the page where the bar was. The test in the browser was too fast to see it | 0c258247 |

## Learned

- A test that sends an event to the server does not prove that the control works. Use the form that the person uses
- A hook that loads its code later misses what the server pushed on mount. It must say when it is ready
- A label that changes with the state can move the button that the person is about to click
- The canvas has no undo. Each save is a version, and going back is one click: that is enough for now
- Show all the errors at once, and never lose what a person wrote, also when we fail
- Put the form in a real site of another address. The preview did not show that the colors do not match
- A rule that protects something must live in one place. The one of the playground was good, and the flow did not know it
- What another system sends back is as secret as what we sent
- An address in an answer goes to another computer, so it must be whole
- An example that invents a value hides something that is missing in the product
- Try the flow that a person would make first: find something, and use the answer of the form on it. No example did it without code
- Delete things that others use, and then work with the others
- Run the tests in `e2e/` at the end of each front (`make e2e.browser.headless`, less than 2 minutes). Nobody did since the start, and they had found problems 50 and 51
- A test that removes an option to pass hides the problem. Test the call from the place where the product calls it
- Do two things quickly, one after the other, as a person does. With a pause between them, problem 75 did not exist
- Write the wrong thing that a person would write, such as a sentence without quotes, and read the message as that person
