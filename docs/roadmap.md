# Roadmap

What is missing in the product, in the order to build it. This file also records the progress and
what each part taught us, so read it before you continue the work.

**Out for now:** OAuth connections, SSO, and email as a step or a trigger.

## How to use this file

- Work from the top. Finish one part before the next one starts.
- `[ ]` to do, `[~]` started, `[x]` done and verified. Mark a task in the same commit as its code.
- Write each decision and each surprise under **Decisions** or **Learned** of the part.

A part is done when:

1. The tests came first, and the whole suite, `make lint` and the browser tests pass.
2. Its screens use the shared components, with icons, and somebody looked at the screenshots.
3. The guide explains it, and the Examples project has an example that works.
4. The `AGENTS.md` files, the changelog and this file say what changed.

## Progress

| # | Part | Status |
|---|------|--------|
| 1 | Safe webhooks | Done |
| 2 | One way to do each thing | Done |
| 3 | History that does not grow forever | Done |
| 4 | Files | Done |
| 5 | Knowledge base | Done |
| 6 | Branches that join again | Done |
| 7 | Limit of AI spending | Done |
| 8 | Copy, import and promote flows | Done |
| 9 | Quality tests for the AI of a flow | Done |
| 10 | Chat inside a site, with answers as they are written | Done |
| 11 | Login in two steps | Done |
| 12 | Audit screen | Done |
| 13 | Approval pages for people without an account | Done |
| 14 | One way to move around: shared lists | Done |
| 15 | One way to move around: a list for each kind of thing | Done |
| 16 | One way to move around: one way to create | Done |
| 17 | One way to move around: one header for the editors | Done |
| 18 | One way to move around: the menu and the first screens | Done |
| 19 | One way to move around: without the tree | Done |

## 1. Safe webhooks

- [x] Each flow has a secret. The caller sends it, or signs the raw body with it
- [x] The usual signatures work without any setting
- [x] The flow reads the headers and the query in `state["request"]`, without the secret ones
- [x] A limit of calls for each flow, with `429` and `retry-after`
- [x] See, copy and change the secret in **Automation**
- [x] Guide, example, browser test

**Decisions**

- One way only: no open flows and no choice of protection. The header of the request says if it has
  the secret or a signature.
- `resume_url` and `status_url` need no secret. The id of the execution cannot be guessed, and the
  flow gives the address to another system, which must not have the secret of the flow.
- The limit counts only the calls that have the secret. If not, anyone could use it up.
- No limit for each address: the secret already says who can call.
- The playground gets its project from the executor and never from the code it runs, because that
  code could ask for the flows of another project.

**Learned**

- `Webhook Idempotent` only pretends to know the events of before, by a prefix in the id. It needs a
  table, and a flow template cannot create one yet. Part 8 brings this.

## 2. One way to do each thing

Nobody uses the product yet, so nothing has to keep working as before. Remove what is there only
for an older version, and never add more of it.

- [x] One address for each screen: without the routes with no organization, `/apis/new` and `/apis/:slug`
- [x] One address for each API: `/api/:org/:project/:api`
- [x] One name for the env vars in a flow: `{{env.NAME}}`
- [x] One way for the AI to change the code of an API: a run plans it, and each fix is an edit by file
- [x] One list of the things of a project, with all of them
- [x] One rule of who can enter a project: `Projects.enter/2`
- [x] The functions, components, tables and files that only repeat another one, or that nobody uses

**Decisions**

- The dashboards read a list of projects. The one of the organization has the projects that the person
  can enter, so it needs no rule of its own.
- The database refuses a page with a parent in another project. A check in the code would need to be
  in each function that changes the parent.

**Learned**

- Removing the second way showed bugs that it hid. The sidebar checked the role of the open project for
  the items of all of them. A list stopped at 50 items. A fix of the AI to the tests lost its change to
  the code. A run that ended its budget lost what it had done.
- What nobody uses is easy to find with a script that counts the names. Tests do not count as use.
- Documents about the code get old in silence. Compare the names in the `AGENTS.md` files with the code
  after each part.

## 3. History that does not grow forever

- [x] Delete old executions of flows, calls of APIs and agent runs, in small batches
- [x] Never delete one that still runs or waits
- [x] Choose for how long to keep them, for each project, with a default that works
- [x] The history loads by page, with a filter by status
- [x] Guide, browser test

**Decisions**

- One setting for each project, in days, and 90 at first. No setting for each kind: nobody wants to
  think about four of them. 30 is the minimum, because the dashboards show the last 30 days.
- The project of examples keeps everything: the guide shows its runs.
- The time counts from the end, and a sub-flow goes with the execution that started it.
- An agent run with a proposal or a plan that did not end stays.
- The numbers of AI use and the metrics of APIs stay. They are small, and the dashboards need them.
- The cleaning is hourly, not once a night: a server that is off at that time would never clean.
- The filter and the page are in the address, so a reload and the way back from a run keep them.

**Learned**

- Answers of forms and conversations of chats are executions. The settings and the guide must say
  that they go too, and how to keep them.
- Ecto reads an empty text as the default of the field, not as `nil`. A form where empty has a
  meaning must change it before.
- The form of the settings could change fields that only the samples use. An `update_changeset`
  lists only what a person can change.
- `versions` (audit) and the expired `users_tokens` also grow. See part 12.

## 4. Files

- [x] Keep files in the database, with their project, type, size and who sent them
- [x] A limit of size and of space, and the files that nobody uses are deleted
- [x] Download only with access to the project, or with a signed address that expires
- [x] A file field in the Start step, so forms, webhooks and runs by hand accept files
- [x] Send files in chats
- [x] The AI step reads images and PDF files
- [x] The HTTP step sends and receives files
- [x] A file column in tables
- [x] A Files screen in the project
- [x] Guide, example, browser test

**Decisions**

- Data has a reference and never the content, so a file fits in any JSON: an execution, a row, a
  message. The id is what counts, and the rest is written again from the database.
- The content is in PostgreSQL, in pieces of 256 KB. One backup has everything, a file goes away with
  its project, and no code opens a path. The cost is a larger database, so each project has a limit.
- No setting of where to keep the files. An S3 would be a second way.
- A file stays while something has it. Nobody chooses for how long: it follows the history and the rows.
- The address to share is a random token in the database and not a signature, so **Stop** works at once.
  Only the pages without login use a signed key, because they show many files.
- `{{input.photo.link}}` creates the address by itself. A step of its own to share a file would be
  one more thing to learn.
- A webhook with a form needs the secret in the header. We read the form
  only after we know who sends it.
- A CSV has only the names of the files, and cannot bring them back.

**Learned**

- The type that a browser says is only a suggestion. The first bytes say what a file is, and only
  images and PDF files open in the browser.
- The input of a file must stay in the page while the files go up. When it left the page at the limit
  of files, the upload stopped without an error.
- An upload does not come as an event, so the check of the policy by event does not see it.
- Files that arrive before the person sends the form need an owner and an end: they count in the space
  of the project, and go away after an hour.
- A message with only files has an empty text, and the Start step refuses that. Its text is the names
  of the files.

## 5. Knowledge base

- [x] Collections of documents: files, pages of the project and text
- [x] Split and index in the background, with the state of each document on the screen
- [x] Search by meaning and by words together
- [x] Works without a provider of embeddings, only by words
- [x] A tool of the AI step, and a step of its own
- [x] The answer says which documents it used, and the chat shows them
- [x] Try a search on the screen of the collection
- [x] Guide, example, browser test

**Decisions**

- The search uses only PostgreSQL. The words use its dictionaries, one language for each collection. The
  meaning is one bit for each number, which `bit_count` compares, and then the numbers of the best ones.
  A vector extension would need another image of the database for everybody who installs.
- The two lists join by the place of each piece, because their numbers cannot be compared.
- The words work alone. A provider that fails, or that was deleted, makes the search worse and never
  stops a flow.
- We read PDF, Word and HTML ourselves, in a process with a limit. No other program, no new dependency.
- The model writes a mark after what it takes from a piece, and the chat changes it into a number. A mark
  that no search gave goes away, so the model cannot invent a source.
- A search never waits for approval: it only reads.
- A page of the project follows its changes. A file is as it was sent.
- The model is written by hand when the catalog does not know it, so a local server also works.

**Learned**

- A call to a model needed a person, and deleting the person deleted what they spent. The spending
  now stays without a name, and work in the background needs nobody.
- Numbers of different models cannot be compared. Another model clears them all and reads again.
- A scanned PDF has no text. The screen says it, in the place of an empty document.
- A page is saved many times while somebody writes. A delay and a hash of the pieces avoid paying for
  the same text again.
- A Word document is a ZIP file, and a small one can become gigabytes. Compressed data is opened a part
  at a time, inside the process with the limit.
- `cost_micros` is a whole number, so a small call costs 0. Part 7 needs a finer unit.

## 6. Branches that join again

A step can have many steps before it, so what comes after the branches is there only once.

- [x] A step can have many entries. It runs once, after all the branches that are active
- [x] What it receives when one branch arrives, and when many do
- [x] Undo, resume, run again from a step and the test of a fix still work
- [x] The editor connects them, and the AI that builds flows knows it
- [x] Guide, example, browser test

**Decisions**

- No step of its own to join. Any step can have many entries, and it waits for the ones that will come.
- What the step receives depends on the drawing and not on the run. When a decision lets only one branch
  arrive, `input` is its result, as always. When more can arrive, `input` has each result by the id of its
  step, also when only one came. A shape that changes with the run would break the next step one day.
- The panel of the step says which case it is, with the text to copy for each result.
- The state has what every branch wrote. The same variable from two branches always ends the same way.
- No choice of "wait for all" or "wait for the first". One way, and the most useful one.

**Learned**

- Each branch has a whole copy of the state. To join them, the old value of one must not win over the
  new value of the other, so each variable needs the place of the step that wrote it.
- To test one step with the data of a run, that needs every step before it, and not only the last one.
- A decision with a skip condition lets all its branches run, so it does not count as a decision.
- The walk of a tree visits a step once for each way to it. With 30 joins in a row that is a billion
  visits. One pass in the order of the steps does the same work in any flow.

## 7. Limit of AI spending

A chat that many people use can cost a lot, and now a limit stops it.

- [x] A monthly limit for each project, and an optional one for each flow
- [x] Refuse the next call when the limit is reached, with a clear message
- [x] Warn before it, on the screen
- [x] Show what each flow, chat and agent spent
- [x] Guide, example, browser test

**Decisions**

- One check, in the only path that calls a model, and one error with its own message. No screen and no
  step writes another text for it.
- The call that passes the limit ends, and the next one does not start. To guess the cost before the call
  would refuse calls that fit.
- One unit for money in all the code: millionths of a dollar. A person writes dollars.
- The page of the spending took the place of the LLM tab of the dashboard. It goes by month, because
  the limits and the bills do.
- What a sub-flow spends counts for its own limit, and for the chat where the first flow began.
- The warning is above every page of the project, from 80% on, and not only where the limit is set.

**Learned**

- The cost was a whole number of cents, so most calls cost 0. Any sum of small things needs a unit
  smaller than the smallest of them.
- The prices written in an integration never became a cost: ReqLLM reads other fields of the model. Only
  a test with a real call and a price found it.
- A model without a price costs 0 for a limit. The page counts these calls and says what to do.

## 8. Copy, import and promote flows

A flow goes to another project, or to a file, with all that it needs.

- [x] Duplicate a flow
- [x] Export a flow with what it needs: sub-flows, tables without rows, names of env vars
- [x] Import it, and see first what will be created and what is missing
- [x] Send a flow from one project to another and update it there later, with the changes in view
- [x] Never export secrets or their values
- [x] Guide, browser test
- [x] Templates bring what they need: Webhook Idempotent has its table, and Sub-flow Orchestrator its flows

**Decisions**

- One package for the file, for another project and for the templates, and one plan before it is written.
  What the person saw is what happens: when the project changed meanwhile, nothing is written.
- The slug is what a thing is called in every project. It never changes, so it finds the copy again
  without a new column, and a package has no ids.
- An import only adds. A table gets columns, a flow gets a version, and nothing is deleted.
- The name, the limit of AI spending, the schedules, the forms and the chats belong to the project,
  so they do not travel. A copy in the same project keeps the limit.
- A secret that somebody typed in a step becomes a variable with the name of the step, and the plan
  asks for it. An empty field would fail later, without saying why.
- A sub-flow and an error flow are of the same project. Before, they could be of another one, where a
  person may not enter, and a copy would not know what to do with them.
- To move a flow or an API that others use is refused, because it would break them. A copy takes all.

**Learned**

- Two flows can call each other. All of them get their id before the first one is written.
- A column that is required cannot be added to a table with rows, so the copy adds it as optional.
- The compiled code of an API stays in memory. After its files change, it has to be forgotten.
- The first render after a page connects put the values of the server back in the fields, over what the person
  had typed. Now what was typed stays, in every form.

## 9. Quality tests for the AI of a flow

- [x] A set of cases for a flow: the input, and what a good answer has
- [x] Create a case from an execution of the history
- [x] Checks by rule (has, equals, a number, a step) and by an AI that grades
- [x] Run all of them on a version and compare with the one before
- [x] No real call to the outside, as in the test of a fix
- [x] Guide, example, browser test

**Decisions**

- The AI of the flow is really called, because it is what is tested. Everything else that reaches the
  outside gives the answer written in the case, and a missing answer is an error that names the step.
- One mechanism for the test of a fix and for a case: the execution has the answers of the outside.
- An AI that did not answer is an error, and not a bad answer. A person reads them in different ways.
- All the checks of a case that need an AI go in one question. It says yes or no and why, never a grade
  from 0 to 10, which nobody can compare.
- The tests have their own queue, so they never delay a real flow, and one case is one job.
- The runs go away with the history. The cases stay, and do not travel with a copy: they have data.
- The example has a case that is not good on purpose, so the guide can show how it gets better.

**Learned**

- To allow one request at a time with a window of 30 seconds compares the clock of the database with the
  one of the app. In a computer that slept they differed by 15 minutes, and two requests passed. Now
  there is no window.

## 10. Chat inside a site, with answers as they are written

- [x] The answer appears while the AI writes it
- [x] A small script that opens the chat inside another site
- [x] Choose which sites can show it
- [x] Forms inside another site, in the same way
- [x] Guide, browser test

**Decisions**

- The page inside another site is the page that already exists, in a frame, with other addresses. The
  style and the scripts of the site cannot break it, and it cannot read them.
- These addresses have no session. Browsers do not send our cookie there, and without a session no site
  can use the login of a person. So a page for the project is never inside another site.
- The browser does the check of the sites, with `frame-ancestors`. The list of the script is a second one.
- The text shows only when it is the answer: the AI step is the last one before the End. Each message has
  all the text until now, so a lost one does no harm, and the database has the one that counts.
- An example of a site is part of the product, so a person sees how it looks before touching their own.

**Learned**

- A LiveView without a session needs its own socket. With the usual one, it reloads forever.
- A browser can forbid `sessionStorage` inside another site, and then each access is an error.
- The AI of a quality test did not know that it was in a chat, so it was not the AI that people get.
- A bundler can wrap a script in a module, which a site cannot load. `make lint.bundle` now checks it.
- A flow of a person with the address of an example stopped every update of the Examples project. The
  example now gets another address. Two servers that start together also update it one at a time.

## 11. Login in two steps

- [x] Turn it on with an app of codes, and keep recovery codes
- [x] Ask for the code after the password and after the link by email
- [x] An owner can require it for the organization
- [x] An owner can turn it off for somebody who lost the device
- [x] Guide, browser test

**Decisions**

- No dependency: the codes of the app are 20 lines, and the QR code is made here and drawn as an SVG.
- One field takes the code of the app and the recovery code. Who lost the phone needs no other page.
- A code works once. Five wrong ones stop the check for 15 minutes, for that person and not for the address.
- It is for people. API keys, webhooks and public pages do not change.
- An organization that needs it does not remove anyone: the person turns it on and comes in again. The
  owner must have it before asking for it.
- An owner can only turn it off for a person whose organizations are all theirs. If not, they would open
  the door of the organization of somebody else. The person gets an email.

**Learned**

- A test of a QR code that uses its own reader proves nothing. The reader of the system read 19 texts, and
  the tests keep the pictures that it read.
- Changing the password made a new session, so it also had to go around the question of the code.

## 12. Audit screen

- [x] Who did what and when, for the organization, only for owners and admins
- [x] Filter by person, action and period, and export as CSV
- [x] Record what is still missing: members, roles, keys, env vars, publishing, deletions
- [x] The old records and the expired logins are deleted, as in part 3
- [x] Guide, browser test

**Decisions**

- One way to record: `Audit.record/3` at the end of a pipe. The automatic copies of each row are gone, with
  their dependency: nobody could read them, and they did not know who worked in a LiveView.
- Who did it is said once for each process, where the user becomes known. Contexts do not receive it.
- Each action has its words in one list. An action that is not there raises, and a test looks for them.
- Only what changes who can come in, what is open, secrets, settings, and what is gone. Not each edit.
- A line is saved with what it is about, in the same transaction, and has a copy of the name.
- The logins of a person are of the person. An organization sees them only while the person is there.

**Learned**

- An API was recorded as published by who created it, and a new member as added by themselves. The number of
  the user came from the thing, and not from who was there.
- Behind a proxy every person had the same address, so the limits of calls were one for all. The address
  now comes from the proxy, and only when there is one, or anybody could write it.
- The login had no limit of wrong passwords.
- A page that draws a line behind an icon needs no layers: a line between the icons is enough.

## 13. Approval pages for people without an account

- [x] An approval can have a page with its own address, which expires
- [x] The page shows what the flow asks, and takes one decision only
- [x] The flow receives the address, to send it to the person
- [x] Guide, example, browser test

**Decisions**

- The step chooses the flow that sends the link, and that choice is what gives the approval a page. There is no
  other setting. Another flow must send it, because this one stops at the step.
- That flow is a sub-flow of the step. So the link goes once, also after a deploy, and the step fails when it
  was not sent: if not, a flow would wait for somebody who was never asked.
- The address always has an end, of 72 hours when the step says none.
- The page shows the question and the details, and never the data of the step. Who made the flow chooses what
  a person outside reads.
- The person writes their name. It is not proof of who they are: who has the link can decide.
- The public address of the instance is one setting for all (`Blackboex.public_url/1`), and not one of the files.

**Learned**

- Programs that read emails open each link, so to open the page must decide nothing.
- Enter in a field presses the first button of the form, which would decide. A disabled button before the
  others stops it.
- An approval could be decided in the seconds between the end of its time and the job that closes it.
- The activity said that the server did what a person without an account did.

## One way to move around (parts 14 to 19)

The sidebar showed some things as a tree and others as links, lists were tables or cards, there were three
ways to create and three headers for the editors. Now there is one rule: **the menu opens a screen, the
screen lists the things, and a thing opens in its editor**.

**Decisions**

- Nothing is a tree in the menu. Only pages have a real hierarchy, and it stays in the screen of pages.
- Each list shows cards, with a preview of what is inside. Files, Approvals and Schedules keep their own
  content, because they are a gallery, a queue and a calendar.
- The menu has the areas of one scope. Organization: Projects, Usage, Members, Activity, Settings. Project:
  Overview, then **Build** (Flows, APIs, Playgrounds, Pages), **People** (Forms, Chats, Approvals),
  **Data** (Tables, Knowledge, Files), **Run** (Schedules), and Settings. The groups do not close.
- An organization opens in Projects. Its charts are in Usage.
- To move a thing to another project is an action, and not a drag.
- The menu changes in part 18, when every screen is there, so nothing is out of reach on the way.

## 14. Shared lists

- [x] One list of the areas, with the name, icon, color and address of each one, for the menu, headers and lists
- [x] One screen of a list: search, filters and order in the address, and what to do when it is empty
- [x] One card, with a place for a preview and a menu of actions
- [x] Rename and delete in one way for every kind of thing
- [x] Tables, Forms, Chats and Knowledge use them

**Decisions**

- A screen of a list only says what there is and how a card looks. `BlackboexWeb.Hooks.ThingList` has the search,
  the order, the pages and the dialogs, so a new kind of thing has them without more code.
- `/new` has the ways to start, and `/new/:from` makes the thing. An empty list shows the same ways.
- A form or a chat asks for its name before it exists.

**Learned**

- The check of the events read again the role in the organization, and not the one in the project. Who lost a role in
  a project kept it in the pages that were open.

## 15. A list for each kind of thing

- [x] Flows: a small drawing of the flow, its status and its last runs
- [x] APIs: method and address, whether it is published, and its last calls
- [x] Playgrounds: the first lines of the code and the last run
- [x] Pages: the hierarchy, to drag and order, with a preview
- [x] Projects: what is inside, what waits and what failed
- [x] Move a thing to another project, from its menu
- [x] To open Pages or Playgrounds creates nothing

**Decisions**

- A flow that works with other things of its project does not move: the person copies it, and all of it goes.
- The pages have the order that people give them, so their list has no other order. A search shows where each
  page is.
- A project shows only what people can act on: decisions that wait and runs that failed today.
- What a person can do with a project depends on their role in that project, and not in the one that is open.

**Learned**

- To move a page to the first place left two pages with the same position, so the order was wrong after a
  drag. Now a move gives the others their new positions.
- A new name without letters in a flow, a playground or a page was an error of the database.

## 16. One way to create

- [x] Each kind of thing has `/new`, with starting points
- [x] Without the modals to create
- [x] "Describe it": AI makes the first version of a flow, an API, a playground or a page
- [x] A page can start from a model: meeting notes, project plan, how to, decision, questions and answers

**Decisions**

- To bring a flow from a file is a way to start, and not another button.
- The modals of the tree go away with it, in part 19.

## 17. One header for the editors

- [x] Back, name, status and actions, the same for every editor
- [x] The name opens a search to go to another thing of the same kind
- [x] One layout and one session for lists and editors: the browser does not load the whole page between them
- [x] On a phone, what there is to do goes below the name, and the editors have the menu too

**Decisions**

- The header of a flow keeps what people use all the time. Copy, JSON, Pause and the guide are in a menu, and
  the address of the webhook is only in Automation, next to its secret.
- The pages do not have a status any more: "draft" and "published" changed nothing.

## 18. The menu and the first screens

- [x] The menu of the organization and the one of the project, also on a phone
- [x] One switcher of organization and project, which stays in the same area
- [x] Overview of a project: what waits, what failed, what runs next and what AI spent
- [x] Usage of a project and of an organization: flows, APIs and AI
- [x] Settings has only settings, with one component of tabs

**Decisions**

- The switcher of projects is the one that the headers use for any other thing.
- A screen of the organization has the menu of the organization, and not the one of the last project.
- An empty project shows what can be made in it, and not charts with zeros.
- The addresses follow the menu: the numbers are in `/usage`, and API keys, env vars, people and AI providers in
  `/settings`.

**Learned**

- The flows and the APIs had two reports, with other names for the same numbers. Now one query makes both.
- `/projects/new` was read as a project with the name "new", so the Guide link opened the wrong page.
- A chart with few numbers repeated the zero, because it wrote a half as a whole.

## 19. Without the tree

- [x] Remove the tree, its drag, its saved preferences, the modals and the old headers
- [x] The guide and the browser tests use the new way

**Learned**

- The tree needed a message from each screen that changed a name. The menu has only areas, so nothing there gets old.
