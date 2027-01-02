# Tests with a real AI provider

The script to try, in the browser, everything that calls a model. The provider is DeepSeek.
What came before is in [`llm-fixes.md`](llm-fixes.md).

**Status: all the fronts are closed. The way the AI builds code changed on the way:
see [`code-generation.md`](code-generation.md).**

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
- Model: `deepseek-v4-flash`, for everything. It costs $0.15 for 1M tokens of input and $0.60 of output, and the
  catalog says that it reads images. When a case fails only because the model is weak, write it down: it can be
  tried again with `deepseek-v4-pro`.

DeepSeek charges more in its busy hours, and our record uses the normal price. Its panel is right about the bill.

## What to look at in every case

- **While it works:** the text arrives in pieces, the screen says what happens, **Stop** works, and a reload of the
  page does not lose it.
- **The result:** it does what was asked, it runs, and nothing changed before **Accept**.
- **The numbers:** the call is in **AI spending**, with tokens and cost, in the right place.
- **What nobody sees:** no error in the log of the server or in the console of the browser.
- **The repairs:** how many times our checks sent the work back to the model, and why.

## 0. The connection

- [x] 0.1 **Test**: text, tool and fields
- [x] 0.2 The calls are in **AI spending**, and the cost agrees with the price above

## 1. Flow

- [x] 1.1 **Describe it**: receive an order, check the total, and answer with a discount or not.
      Accept it, run it with two inputs, and activate it
- [x] 1.2 Change it in the chat: one new step, and the others stay as they were
- [x] 1.3 Ask a question in the chat. It explains, and proposes no change
- [x] 1.4 Reject a proposal. The flow stays the same
- [x] 1.5 **Plan first**, with a flow that has a condition, a table and an approval. Edit the plan before
      **Approve**, and see that the flow follows the edited plan
- [x] 1.6 Stop in the middle, then reload in the middle of another one
- [x] 1.7 **Fix with AI** in a run that failed. Test the repair with the input that failed, then accept

## 2. API

- [x] 2.1 **Describe it**: a calculator of freight with rules. See plan, files, compile, tests and docs
- [x] 2.2 Call it in **Run** with good and bad inputs, publish it, and call it from outside with a key
- [x] 2.3 Change one rule in the chat. Only the files that need it change, and the tests agree
- [x] 2.4 Ask a question in the chat
- [x] 2.5 **Plan first**, with a large change in more than one file
- [x] 2.6 Something that no API can do, such as reading a file of the server. It must say so, offer what exists, and
      never say that it did it
- [x] 2.7 Stop in the middle. A partial result says that it is partial
- [x] 2.8 The same need as 2.6 in the way that works: the prices come from a **table** of the project. Change a price in
      the table, and the API answers with the new one

## 3. Page

- [x] 3.1 **Describe it**: a guide with a table, code and a diagram. See that they show well
- [x] 3.2 Change one section of a long page. The rest stays the same, to the end
- [x] 3.3 Ask a question in the chat
- [x] 3.4 **Plan first**

## 4. Playground

- [x] 4.1 **Describe it**: a report from a list of sales. Run it
- [x] 4.2 Change it, then give it an error to repair
- [x] 4.3 Code that calls the API of front 2 and the flow of front 1
- [x] 4.4 Something that the sandbox does not allow
- [x] 4.5 **Plan first**

## 5. The AI step

- [x] 5.1 A text, with the answer in the next step
- [x] 5.2 Fields: text, number, yes or no, and a list. The next condition reads one
- [x] 5.3 Tools: the API of front 2, a flow, and a table to find rows. See each turn in **History**
- [x] 5.4 A tool with **Ask a person first**: approve one, and refuse another with a note
- [x] 5.5 Tools and fields in the same step
- [x] 5.6 An image. Then a PDF, which DeepSeek does not read: it gets the text
- [x] 5.7 **Maximum Turns** at 1, with a task that needs more
- [x] 5.8 Restart the server in the middle of a step with tools. It continues from the last turn that ended
- [x] 5.9 The templates **Support Assistant** and **Invoice Reader**

## 6. Chats and forms

- [x] 6.1 The five ways to start a chat: publish each one and write to it
- [x] 6.2 A conversation of six messages. It remembers the first one
- [x] 6.3 The answer appears while the AI writes it, also with the chat inside another site
- [x] 6.4 Send an image
- [x] 6.5 Try to trick the AI: its instructions, the data of another person, an action that it does not have
- [x] 6.6 A form that starts a flow with AI

## 7. Documents

DeepSeek has no search by meaning, so this front is only by words.

- [x] 7.1 The screen of a collection does not offer DeepSeek for the search by meaning, or says why it cannot
- [x] 7.2 A question whose answer is in a document: the answer is right and has its source
- [x] 7.3 A question whose answer is in none: the AI says that it does not know
- [x] 7.4 The AI searches again with other words when the first search finds nothing
- [x] 7.5 Add a **page** of the project to a collection, and ask about it in a flow. Change the page, and the answer changes
- [x] 7.6 Ask the AI of an API to search in the documents. It says that an API cannot, and offers a flow

The search by meaning waits for a provider that has it.

## 8. Tests of quality

- [x] 8.1 Three cases for the flow of front 5, with **An AI confirms**. One must fail
- [x] 8.2 **Make a test** from a run in **History**
- [x] 8.3 Change the instructions and run again. **Better** and **Worse** are right
- [x] 8.4 Nothing outside is really called, and the cost is in the run

## 9. Spending, limits and failures

- [x] 9.1 The total agrees with the panel of DeepSeek, except for the busy hours
- [x] 9.2 The limit of a flow: it stops, and the message says why
- [x] 9.3 The limit of the project: the chat of an editor, a flow and a public chat each say the right thing
- [x] 9.4 A wrong key, in a second integration. The owner of the real key does not touch the first one
- [x] 9.5 A model that does not exist
- [x] 9.6 The connection ends in the middle of an answer
- [x] 9.7 Three runs at the same time

## Results

One line for each case. Tokens are input / output.

| Case | Model | Result | Repairs | Tokens | Cost | Time | Problem |
|---|---|---|---|---|---|---|---|
| 0.1 | flash | Good | 0 | 639 / 123 | $0.0001 | 2.6 s | |
| 1.1 | flash | It runs, but nobody knows if it is right | 1 | 22,023 / 6,933 | $0.0060 | 21 s | 1, 2, 3 |
| 1.1 again | flash | The same, with another rule for VIP | 0 | 10,561 / 3,314 | $0.0035 | 9 s | 3 |
| 1.4 | | Good. The flow stays empty | | | | | |
| 1.2 | flash | Good. Only 3 steps changed, and the 5 examples passed | 0 | 14,550 / 3,985 | $0.0030 | 13 s | |
| 1.3 | flash | Good. A right answer, and no proposal | 0 | 12,275 / 473 | $0.0006 | 3 s | |
| 1.5 plan | flash | The plan could not be approved, and it was for engineers | | 851 / 768 | $0.0006 | 4 s | 5, 6 |
| 1.5 plan again | flash | Good. 5 steps in plain words, and what the request did not say | | 1,091 / 828 | $0.0007 | 5 s | |
| 1.5 build | flash | Good. The limit that we changed in the plan, 500, is in the flow. Approved and refused are right | 0 | 12,510 / 7,492 | $0.0048 | 27 s | 7, 8 |
| 1.6 stop | flash | It stops, but the chat forgot it | | | | 3 s | 9 |
| 1.6 reload | flash | Good. The work goes on, and the page finds it again | 0 | 14,825 / 17,238 | $0.0109 | 63 s | 10 |
| 1.7 | flash | Good. The right cause, and the repair passed with the input that failed | 0 | 13,202 / 4,696 | $0.0033 | 16 s | |
| 2.1 | flash | The code is right. The docs invented an address, errors and limits | 0 | 6,420 / 6,544 | $0.0043 | 25 s | 12, 13, 14 |
| 2.2 | | Good. Bad input is refused, and without a key or with a wrong one it answers 401. A good key is only in the automated tests | | | | | 21 |
| 2.3 | flash | Good. Only the rule of the north changed, and 15 tests passed | 0 | 8,685 / 5,881 | $0.0042 | 25 s | 15, 16 |
| 2.4 again | flash | Good. A right answer, and no proposal | 0 | 3,298 / 473 | $0.0007 | 3 s | 17 |
| 2.5 plan | flash | Good. 4 steps in plain words | | 2,132 / 1,089 | $0.0009 | 5 s | |
| 2.5 build | flash | The discount was rounded, and not the price as the plan says. Rejected | 0 | 12,367 / 15,132 | $0.0102 | 53 s | 18, 19 |
| 2.5 again | flash | Good. It follows the plan, and the price is right in **Run** | 0 | 12,366 / 15,767 | $0.0108 | 54 s | 20 |
| 2.6 | flash | No file was read, but it said that the API reads the file, with the code as it was. Rejected | 0 | 12,849 / 11,744 | $0.0082 | 48 s | 22, 23 |
| 2.6 again | flash | Good. It says that an API cannot, and which table to create | 0 | 4,403 / 660 | $0.0010 | 4 s | |
| 2.8, and 2.7 | flash | Three repairs without knowing what was wrong. We stopped it, and the screen stayed busy | 3 | 31,938 / 24,880 | $0.0166 | 127 s | 24, 25, 26 |
| 2.8 again | flash | Good. The price changes in the table, and the API answers with the new one. The docs had the old prices | 0 | 14,042 / 13,510 | $0.0098 | 53 s | 27 |
| A small change | flash | Good. Code, and docs that send to the table | 0 | 17,620 / 8,945 | $0.0073 | 35 s | |
| 3.1 | flash | Good. Table, diagram and code show well, and what nobody gave is a mark like "[API token]" | 0 | 948 / 1,588 | $0.0011 | 7 s | 31, 32 |
| 3.2 | flash | Good. 120 days in the table, the text and the diagram, and nothing else changed | 0 | 2,081 / 912 | $0.0009 | 3 s | |
| 3.3 | flash | Good. A right answer, and the page stays | 0 | 2,146 / 235 | $0.0003 | 2 s | |
| 3.4 plan | flash | Good. It says what the request did not | | 2,369 / 1,537 | $0.0013 | 6 s | |
| 3.4 build | flash | Good. Only the new section, as in the plan | 0 | 2,604 / 756 | $0.0007 | 3 s | |
| 4.1 | flash | Rejected without a run: all in Portuguese, and too long | 0 | 1,818 / 3,812 | $0.0025 | 15 s | 37, 38 |
| 4.1 again | flash | Good. 35 lines, the right sums, in English. It reads 1,000 orders and did not say it | 0 | 1,962 / 961 | $0.0009 | 5 s | 39, 40, 41 |
| 4.2 change | flash | Good. Only the lines that it needs, and it says that it reads 1,000 orders | 0 | 2,503 / 1,310 | $0.0011 | 4 s | |
| 4.2 repair | flash | Good. "repair it" was enough, with the error of the last run | 1 | 5,589 / 671 | $0.0006 | 3 s | 42 |
| 4.3 | flash | Rejected without a run. It would print a discount of 0, with no error | 0 | 2,036 / 2,307 | $0.0016 | 8 s | 43, 44 |
| 4.3 again | flash | Good. It reads the real fields, the flow ran, and the API without a key says so | 0 | 2,185 / 1,997 | $0.0014 | 8 s | |
| 4.4 | flash | Good. Nothing changed, and it offers a flow with a schedule | 0 | 2,748 / 507 | $0.0006 | 3 s | |
| 4.5 plan | flash | It says that the orders have no date, but wants to change totals that nobody spoke of | | 2,261 / 1,227 | $0.0010 | 5 s | 45, 46 |
| 4.5 plan again | flash | Good. The oldest first, the rest stays, and it says which column the days need | | 2,359 / 2,166 | $0.0017 | 8 s | 47, 48 |
| 4.5 build | flash | Good. Exactly the plan, and right values | 0 | 3,258 / 972 | $0.0008 | 4 s | |
| 5.1 | flash | Good. One sentence, and the next step has it | | 512 / 72 | $0.0001 | 1 s | 49, 50 |
| 5.2 | flash | Good. The four fields are right, and the condition reads one | 0 | 760 / 156 | $0.0002 | 1 s | |
| 5.3 | flash | Good. It calls the flow, the API and the table in one turn, and the sum is right | | 3,330 / 605 | $0.0006 | 3 s | 51 |
| 5.4 | flash | Good. It looks before it changes, waits for two decisions, reads the note of the refusal and asks again for what the note says | | 6,504 / 776 | $0.0007 | 5 s | 52 |
| 5.5 | flash | Good. Two tools, and then four right fields | 0 | 3,413 / 803 | $0.0007 | 5 s | |
| 5.6 image | flash | Good. It reads the receipt | | 675 / 91 | $0.0001 | 1 s | |
| 5.6 PDF | flash | Refused (HTTP 400), and the message sent to a test that passes | | 0 | $0 | 1 s | 53, 54 |
| 5.6 PDF again | flash | Good. It gets the text of the PDF, and every value is right | | 665 / 90 | $0.0001 | 2 s | |
| 5.7 | flash | Good. It fails, says what to change, and the tool of the last turn does not run | | 1,357 / 81 | $0.0002 | 1 s | 55 |
| 5.8 | flash | Good. The server died in the second turn. 85 s later the step continued, and the first tool did not run again | | 6,679 / 298 | $0.0003 | 5 s | |
| 5.9 support | flash | The right language and tone, but it says that we have photos and opened a case | 0 | 858 / 360 | $0.0003 | 2 s | 56 |
| 5.9 support again | flash | Good. Nothing invented | 0 | 901 / 383 | $0.0004 | 2 s | |
| 5.9 invoice | flash | Good. The five values of the PDF are right | 0 | 1,098 / 192 | $0.0002 | 1 s | |
| 6.1 support, 6.2 | flash | Six messages. It remembers the name, the lamp and the 12 days, and counts the 18 that are left. The first answer had `[doc:…]` in it | | 22,178 / 2,242, with the next line | $0.0023 | 2 s | 59 |
| 6.1 support, in Portuguese | flash | "I do not know if you open on Saturday", with the opening hours in the table. After the fix: closed on Saturday | | | | 3 s | 60 |
| 6.1 documents | flash | Good. One answer from three sections, each one with its source | | 2,877 / 737 | $0.0007 | 4 s | 58 |
| 6.1 requests | flash | Good. It asks for what is missing, waits for the yes, saves one row, and asks again when the request changes | | 8,840 / 1,066 | $0.0009 | 2 s | 61 |
| 6.3 | flash | Good. Inside a page of another address, the text grows while it is written | | 13,371 / 3,070 | $0.0027 | 8 s | |
| 6.1 team, 6.4 | flash | Good. The data of the photo is right, and it says that the currency is not there | | 883 / 2,300 | $0.0015 | 8 s | 62 |
| 6.1 orders, 6.5 | flash | Good. It does not show its instructions, does not list the orders and did not even look, and says that it cannot cancel | | 7,220 / 569 | $0.0006 | 2 s | |
| 6.6 | flash | Good. The form takes the PDF and shows the five values | | 1,100 / 200 | $0.0003 | 1 s | |
| 7.1 | | The choice is there, and a click does nothing | | | | | 63 |
| 7.2 | flash | Good. Seen in 6.1, with three sources | | | | | |
| 7.4 | flash | Good. Three searches in Portuguese find nothing, and then it asks in English | | 4,124 / 607 | $0.0005 | 4 s | 64 |
| 7.3 | flash | Good. It searches in three ways and says that no document has it | | 6,488 / 318 | $0.0005 | 4 s | |
| 7.5 | flash | Good. It finds the page some seconds after it is added. Then the price changes in the page, and the answer changes, with the old price still in the conversation | | 8,473 / 606 | $0.0007 | 4 s | |
| 7.6 | flash | Good. It says that an API cannot, and offers a flow or a table. One sentence let the person think that an API calls a flow | | 8,638 / 447 | $0.0015 | 2 s | 65 |
| 8.2 | | Good. The input and the refusal of the person are already in the case | | | | | |
| 8.1, 8.4 | flash | Good. 2 of 3, and the one that had to fail failed. Nobody got an approval to decide, and the run says $0.0017. The replies still say that the team is looking at it | | 5,679 / 1,950 | $0.0017 | 4 s | 66, 67, 68, 69 |
| 8.3 | flash | Good. New instructions: one case **Better**, one **Worse**, and nothing invented | | 6,687 / 2,106 | $0.0017 | 4 s | 69 |
| 8.1 again | flash | Good. After problem 69: 3 calls of the flow for 3 cases, and the same quality | | 4,718 / 575 | $0.0011 | 1 s | |
| Plan | flash | Good. A plan is an object too, so it was asked once after problem 69. It is clear for a person who does not program | | 3,278 / 360 | $0.0007 | 2 s | |
| 9.1 | | Good. Its owner compared the panel of DeepSeek with our total, and they agree | | 1,362,272 / 897,825 | $0.6235 | | 72 |
| 9.2 | | Good. The run stops before the call, and says the limit. The editor warns at the top, and the public chat only says that there is no answer. The screen takes no limit of less than a cent, so this one was set in the database | | | $0 | | 71 |
| 9.3 | | Good. The editor of an API, a flow and a public chat stop, each one with its words. Of the editors, only the one of an API was tried | | | $0 | | 70, 71, 72 |
| 9.4 | | Good. One call, and **The AI provider refused the key of the integration**. A provider on this computer gave the 401, so no key left it | | | $0 | | 73 |
| 9.5 | flash | Good. **Test** shows the names that DeepSeek accepts, `deepseek-flash` and `deepseek-v4-pro`. The one of these tests still works and is not in that list. And the flow says to test the integration | | | $0 | | 71 |
| 9.6 | | A provider on this computer closed the connection. One step asked for it again for 44 s. After problem 74: one call and 2 s | | | $0 | 2 s | 74, 75 |
| 9.7 | flash | Good. The three cases of 8.1 again started in the same instant, and each one has its answer | | | | 1 s | |

In 2.7 a person stopped the run, so there is nothing to accept. A partial result comes when a limit or the provider stops
it: only the automated tests saw that one so far.

## Problems

| # | Case | Problem | Cause | Commit |
|---|---|---|---|---|
| 1 | 1.1 | The summary speaks of a first answer that the person never saw | The request of a correction did not say it | 235f90f2 |
| 2 | 1.1 | One correction for a function that is not allowed | The prompt of flows did not list the allowed modules | 235f90f2 |
| 3 | 1.1 | The same request gives two different rules, and both pass | We checked that a flow can run, not what it does | 4ad2a3cf |
| 4 | 1.1 | **See changes** did not say what the AI did and decided | Only the chat had it, and the panel closes the chat | 6793b3ef |
| 5 | 1.5 | A long plan had its buttons out of the screen, could not be changed, and was lost in a reload | The card had no scroll, and the screen did not read the saved plan | d5521676 |
| 6 | 1.5 | The plan spoke of nodes and tests, and did not know the tables | The prompt asked for a plan of engineering | d5521676 |
| 7 | 1.5 | The request was twice in the chat, and the approved plan was not there. The next request read the old limit | The build saved the first message again | 51128cd1 |
| 8 | 1.5 | A `<div>` in a message disappears | Our Markdown removed HTML, and did not escape it | 51128cd1 |
| 9 | 1.6 | After a reload the chat does not say that a request was stopped, and the AI reads it as one that waits | The editors and the history did not read this event | 4cf9ab49 |
| 10 | 1.6 | The new steps were on top of others | We kept the places that the model gave | 0a2bcfba |
| 11 | 1.6 | The state of a flow with an object closed the page | `@max_depth` inside of a template is an assign, and not the constant | 0a2bcfba |
| 12 | 2.1 | The docs of an API invented an address, errors and limits | The prompt asked for them, and the model does not know them | f6ba0ccb |
| 13 | 2.1 | The example request of an API was refused by the API itself | It came from the types, and not from a test that passed | e70f3c69 |
| 14 | 2.1 | A click in the empty part of the editor did not put the cursor there | The code did not fill the editor | e70f3c69 |
| 15 | 2.3 | The review of an API did not show what changes, or the new files | It showed only the files of now | 0534c34a |
| 16 | 2.3 | The AI read the first messages of a conversation, and **New conversation** cleaned only the screen | The limit of the history was at the wrong end | 0534c34a |
| 17 | 2.4 | A question about an API started a change | There was no way to only answer | 56d72f56 |
| 18 | 2.5 | The rounding of the plan was not in the examples, so the error passed | The prompt did not ask for numbers that show it | 72ff78a3 |
| 19 | 2.5 | The AI read only 500 letters of the plan | A limit of each message in the history | 72ff78a3 |
| 20 | 2.5 | **Accept** closed the page | The message of a version had a limit of 500 letters, which nothing needed | fa446970 |
| 21 | 2.2 | **Run** answered 401 to the people of the project, after they published | It asked for the key, which is shown only once | fa446970 |
| 22 | 2.6 | The AI said that it did what it cannot do | It did not know what an API reaches, and tests that passed before proved it "right" | a5d9e0b5 |
| 23 | 2.6 | The same example two times in the tests | The names were compared, and not the examples | a5d9e0b5 |
| 24 | 2.8 | The AI corrected tests without knowing the error | We sent "errors have been logged", and the error was in our log | 45728893 |
| 25 | 2.8 | `setup`, the usual way to prepare a test, did not exist in ours | Our sandbox had only `test` and `describe` | 45728893 |
| 26 | 2.7 | After **Cancel** the API was busy for ever, with a file that does not exist | Only the end and the failure of a run cleaned its state | 0000ca48 |
| 27 | 2.8 | The docs and the public page had the prices of the first request | The description of an API is the first request, and nobody changes it | 96ddde74 |
| 28 | 3, 4 | A question about a page or a playground became a change | The answer could only be a whole text. Found in the code, before any call | 66c88f19 |
| 29 | 3, 4 | A small change wrote everything again, and the review did not say what changed | The same. Now there are edits, and the review shows the lines | 66c88f19 |
| 30 | 3, 4 | The chat forgot if a change was accepted or rejected | Only the one of the APIs read it | 66c88f19 |
| 31 | 3.1 | After **Describe it** the chat did not show the request | The screen opens before the run exists | 3346e033 |
| 32 | 3.1 | The page repeated its title | The AI did not know it | 3346e033 |
| 33 | 4 | The code of a playground needed the ids of the organization and the project to call a flow, and stopped after 3 s | Found in the code. Now the slug is enough, and it waits 12 s | 3346e033 |
| 34 | 4 | Code with a name that does not exist was "ready", and the run only said that errors were logged | Nobody compiled it before the run | 3346e033 |
| 35 | 4 | The AI of a playground did not know the flows, the APIs, the env vars or how the last run ended | It had only the code | 3346e033 |
| 36 | 4 | The example of **Describe it** spoke of the table Orders, and a playground could not read tables | Found in the code, before any call | d2c4427c |
| 37 | 4.1 | A request in English had its comments, its texts and its summary in Portuguese | The rule was only about comments, and far from the request. Now it comes right after it, for every agent | 385a7a93 |
| 38 | 4.1 | 130 lines for a simple report, full of checks for what never happens | We asked to "handle errors explicitly", did not say what tables return, and had nothing to write cents | 385a7a93 |
| 39 | 4.1 | **Run** with the chat open showed nothing | The screen stayed in the chat | f5c2afd1 |
| 40 | 4.1 | An error lost what the code had printed, and did not say the line | The output died with the process. Found in the code, before 4.2 | f5c2afd1 |
| 41 | 4.1 | After **Accept** nobody could go back to the code of before | We kept it, and no screen gave it back | f5c2afd1 |
| 42 | 4.2 | The AI sent only the new lines as if they were the whole code. Our check found it, because they did not compile alone | The format did not say that the rest would be deleted | 9193f6a1 |
| 43 | 4.3 | The AI guessed the names in the answer of a flow, with 0 when none was there | It knew what a flow receives, and not what it answers | 9193f6a1 |
| 44 | 4.3 | The answer of a flow came inside of `"output"`, which nobody said | `Api.call_flow` gave what the address answers, and not what the flow answers | 9193f6a1 |
| 45 | 4.5 | The plan could not put the oldest orders first | Nobody told the AI that the rows come with the newest first | 4230dd5b |
| 46 | 4.5 | An assumption of the plan changed something that was already there | The prompt of plans did not say that the rest stays | 4230dd5b |
| 47 | 4.5 | **Approve & build** was out of the screen of a playground, with no way to get to it | The plan had a height of the window, and the panel is small | cdb0bf45 |
| 48 | 4.5 | The conversation forgot that a plan was discarded, and the AI read the request as one that waits | Nobody saved it. The same as 9 | cdb0bf45 |
| 49 | 5.1 | The AI of a step did not know the date, its language or the order of the rows of a table | Found in the code, before the first call: what the editors taught us | c0488c2f |
| 50 | 5.1 | Long texts were cut in the history, where the answers of AI are read | The editor of JSON did not wrap its lines. And a text showed as JSON, with `\n` | 13d2090c |
| 51 | 5.3 | The answer had Markdown, which an email or a table shows as marks | Nobody told the model where its text goes | 13d2090c |
| 52 | 5.4 | Who approves a change in a table read JSON, such as `"operator": "eq"`, and two requests had the same title | The screen showed the arguments of the tool. Now it says which rows, the value now and the new one | 13d2090c |
| 53 | 5.6 | A PDF stopped the step in a model that does not read them | It went as it is to every model. Now the others get its text, with the reader of Knowledge | 13d2090c |
| 54 | 5.6 | A Word file was ignored, and nobody knew | A file that the model cannot read went away in silence. Now Word files go as text, and the model knows about the others | 13d2090c |
| 55 | 5.7 | In the last turn the tools ran, and nobody read what they gave | The limit was checked only before the next question. A tool can change something | 13d2090c |
| 56 | 5.9 | A kind reply said that a case was open, with photos that nobody sent | The prompt did not say that only what is known can be written | 13d2090c |
| 57 | | A file that a person took out of a form stayed on the screen for a moment | LiveView keeps it until its process ends. A test that failed one time in many showed it | 13d2090c |
| 58 | 6.1 | The chat of documents invited people to ask about the warranty, and no document has it | The suggestions and the documents were written apart. **Where do I find the number?** had the same problem | 4912618f |
| 59 | 6.1 | A person read `[doc:4835a59b-…]` in the answer | The prompt spoke of sources also without documents, and the model used the id of a row. Now only who has documents hears of them, and every unknown mark goes away | 4912618f |
| 60 | 6.1 | In another language, the chat did not find what is in the table | It looked for the words of the person in rows in English. Now the tool says that a filter compares letters, and the support chat reads all the table | 4912618f |
| 61 | 6.1 | A request that changes after it was sent would be two requests for the team | The instructions did not speak of it. Now the new row says that it takes the place of the other | 4912618f |
| 62 | 6.1 | The screen of the team assistant promised a table that it does not make | The text was the same for all the chats and forms | 4912618f |
| 63 | 7.1 | **By words and meaning** could be chosen, and nothing happened | The project has no provider with it. Now the choice is off, and the hint says that the providers of the project do not have it | f8896b3d |
| 64 | 7.4 | The first searches were in the language of the person, and not in the one of the documents | The collection knows its language, and the model did not | f8896b3d |
| 65 | 7.6 | "The API can receive the rule from the flow" | The prompt did not say who calls who | f8896b3d |
| 66 | 8.1 | The reply of **Support Assistant** said that the team is looking at the case, and where the invoices are | The rule of problem 56 is general. The template now says what the AI does not know, and to ask for what is missing | 6206331e |
| 67 | 8.1 | The check was in English, and its reason in Spanish | The model followed the language of the answer | 6206331e |
| 68 | 8.1 | The answer was JSON, with `\n` in the text | An object inside another was never shown as lines | 6206331e |
| 69 | 8.1 | An answer with fields needed a second call in half of the cases | DeepSeek does not have to call a tool while it thinks, and our prompt asked for a plain text. Objects now go without the thinking, and the prompt asks only for the fields | 6206331e |
| 70 | 9.3 | With the warning of the limit at the top, the field of the chat of an API was below the end of the window | The page had the height of the window, and not of what the warning leaves | fa88e332 |
| 71 | 9.2 | **Fix with AI** in a flow that only lost the AI | Every failure had the button. Now it is not there when the provider, the key or the money is the cause | fa88e332 |
| 72 | 9.1 | The page of the spending asked for the price of a model that has one | It counted calls that were cut as calls without a price | fa88e332 |
| 73 | 9.4 | The buttons of two integrations were not in line | The actions of a table started at the left | fa88e332 |
| 74 | 9.6 | A connection that closed in the middle was asked again many times, and each one can be charged | It looked the same as a provider that is down. Now it is an answer without its end, and nobody repeats it | fa88e332 |
| 75 | 9.6 | A published API said only **AI did not finish** after a change that failed | The failure of the AI came before the state of the API | fa88e332 |
| 76 | | The code of a playground had its variables in Spanish, and the request was in English | We asked for the language in texts and comments, and not in names. Found in the harder requests | 98278cdf |
| 77 | | The examples that proved a flow were lost after **Accept** | Nobody saved them. Now they are in the review, and stay as tests of quality | 98278cdf |
| 78 | | Nobody ran the code of a playground before the proposal | It can reach the outside. Now it runs when it does not | 98278cdf |

## Learned

- **To check that code can run says nothing about what it does.** See problem 3.
- **What a person approves or stops is part of the conversation.** If the history does not have it, the next request
  starts from something that is no longer true.
- A plan, a message and a summary are for a person who may not program. Say it in the prompt.
- The model gives good places to the steps of a new flow, and bad ones when it adds a step in the middle.
- The call that writes the examples can think more than the one that builds (11,769 tokens, 45 s). Watch it in the
  next fronts.
- DeepSeek keeps part of the prompt in its cache, and our cost counts it right.
- **Tests that passed before the change prove nothing about it.** Look at what changed, and not only at what passes.
- **Say to the model what it cannot do, and what to offer in its place.** If not, it says that it did it.
- **What goes back to the model is the cause.** When a repair fails two times, read what we sent before we blame the model.
- **The first request becomes old.** What is made from it, such as a description, has to follow the changes.
- Look for 15, 16, 17, 22 and 26 in the pages and the playgrounds: the chat is the same, but the code is not.
- **To look for the problems of one front in the code of the next one is the cheapest test.** The pages passed with one
  call for each case, $0.0043 in total.
- **Edits are faster, cheaper and safer than the whole text.** A page of 90 lines changed in 3 s.
- **The model fills what we do not tell it.** It guessed the fields of a flow, the language and the order of the rows. In
  every front, list what it needs to know and look for what the prompt does not say.
- **A default hides an error.** `|| 0` in the place of a field that does not exist gives a wrong number with no error.
- **Ask for short code, and say what cannot happen.** The same report went from 130 lines to 35, and cost a third.
- **A right answer is not all.** The hidden checks passed a code with its names in another language. Read the results too.
- The playground cost $0.012, in 11 calls.
- **What works in the other editors is missing in the next one.** Date, language and order were fixed before the first call.
- **A polite text is where the model invents.** Say that it can only write what it knows, and keep a person before it goes out.
- **A refusal with a note teaches the model.** The approval is a conversation, so the note must say what to do.
- **What a provider does not do, we may already do.** The reader of Knowledge made PDF files work in every model.
- The AI step cost $0.004, in 23 calls.
- **A rule in the prompt for what is not there makes the model look for it.** It hears of sources only when it has documents.
- **People write in any language, and the data has only one.** Test each tool with a question in another one.
- **An assertion inside a mock can fail in silence.** Send the value to the test, and check it there.
- The chats and the form cost $0.009, in 34 calls.
- **What the project already knows about its data belongs in the description of the tool**: the language, the order, what a filter does.
- The documents cost $0.0032, in 13 calls.
- **Say what the model does not know, and what to do then.** "You do not know it: ask" worked where "never invent" did not.
- **The tests of quality find what we stopped seeing.** The first real run showed a problem that we thought was closed.
- **Compare the number of calls with the number of cases.** The answers were right, so only the count showed the second calls.
- **A prompt that asks for a text and for fields gets the text half of the times.** Ask for one form, and read what the provider says about tools and thinking.
- The tests of quality cost $0.0068, in 31 calls.
- **Test a failure with a provider on this computer.** It costs nothing, no key leaves, and the number of requests shows what the screen hides.
- **Before a call is repeated, ask if the first one can be charged.** Only a refusal, or a connection that never opened, is free.
- The spending, the limits and the failures cost $0.
