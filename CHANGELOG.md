# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Security
- The HTTP step of a flow cannot call the private network of the server, such as its database, also through a redirect.
  Playgrounds already refused it, but not in IPv6, nor in other ports of the same computer. `PRIVATE_HOSTS` allows hosts
- The value of an env var does not appear in the history of a flow, in the test of a step, in what the AI reads or in the
  output of a playground, also when another system sends it back
- Code in APIs, API tests, flows and playgrounds can only use an allowlist of modules. Before,
  it could reach the database, other projects and the server. Flow expressions and API tests
  had no checks at all. Code that uses other modules no longer compiles: the error names them
- An address waits after 20 wrong passwords
- Behind a proxy, the limits of calls count each person. Before, everyone had the address of the proxy
- Login in two steps, with an app of codes and recovery codes. An owner can require it for the organization,
  and turn it off for a person who lost the phone
- Code in APIs cannot read the cookies or the credentials of the request
- Roles are checked on the server for every event that changes data. Before, any member could
  make themselves an owner, and a project viewer could change settings, keys and content
- "Require API key" applies at once. Before, a published API stayed open until the next restart
- An API that is not published answers only to logged-in members of its project. Before, anyone
  with the address could call it. Playgrounds need the API to be published
- Only owners manage members, and the last owner cannot be demoted
- Pages send a Content Security Policy that blocks inline scripts and scripts from other sites
- Starting a flow by its address needs the secret of the flow, sent or used to sign the request. The
  signatures of GitHub, Stripe, Shopify, Slack and Standard Webhooks work without any setting
- Webhooks of flows have a limit of calls
- A new role in a project applies at once to the pages that are open
- What a person can do with a project depends on their role in it. Before, the menu used the role in the open project,
  so a person could change things in a project they could only see, or see the names in a closed one
- The usage of an organization counts and names only what is in the projects that the person can enter
- A page can only be below a page of the same project
- API responses are always JSON and cannot be read by a browser as a page of this site
- Names in flows and in user code no longer create atoms, which could stop the server
- `make lint` and `make ci` look for security problems (Sobelow) and duplicated code (ExDNA),
  and `make ci` for dependencies with known vulnerabilities

### Added
- A dark or a light look for forms and chats, to go well with the site where they are
- When a form or a chat does not appear in another site, the console of the browser says what to look at
- Every step of a flow can use what started it, in `{{state.start.name}}`. Before, only the first one could, or a flow needed
  a step of code to keep it
- A page that says what happened when an address, or a file, is not there. Before, it was only "Not Found"
- Headers in the panel of an HTTP step. Before, only the AI could write them
- The call that undoes an HTTP step has its headers and authentication, and can use what the first call answered:
  `{{result.body.id}}`. The history says if it worked
- A click in the bar of steps puts the new one in the middle of the line, when the selected step already goes somewhere
- In the editor of flows, a click adds a step already connected to the selected one, with a name. The names of the steps are
  beside the icons, and an empty flow says where to begin
- Cmd+Z and Ctrl+Z undo in the editors of code
- **Restore this code**, in the history of a playground, brings back the code of a run or from before a change of the AI
- The code of a playground can use `Decimal`, for money
- Tests of an API can have `setup`, to put rows in the tables before each test
- Ask something about an API, a page or a playground in its chat, such as why it gives a value. The AI answers, and
  changes nothing
- A playground reads and changes the tables of the project, with `table_find` and the others, as an API does
- The AI of a playground knows the tables, the flows, the APIs and the names of the env vars of the project, and how the last run
  ended, so it can repair the code
- A playground calls a flow or an API of its project only by the slug: `Api.call_flow("new-order", input)`
- Code of a playground that cannot compile says what is wrong, and in which line
- The AI changes only the lines that need it in a page or a playground, and the review shows them before you accept
- The code of an API can be written by hand, in the tab Code. Save compiles it, runs the tests and makes a
  version, and code that does not compile changes nothing
- Files of an API, like a module with rules or more tests, are added, renamed and deleted in the tab Code. It
  happens on Save, together with the code that uses them
- The first time an API is published, its key is created and shown once
- `validation_errors(changeset)` in the code of an API: what is wrong in a request, as sentences
- A person who can only see a project has "View only" beside its name
- Errors of the code of an API and of flows say the file and the line
- A step goes to a flow also with a click, a tap or the keyboard, and not only by dragging
- Leaving a flow or the code of an API with changes that are not saved asks first
- A menu with the areas of the project in groups, or of the organization, in place of the tree. The name of the
  project goes to another one and stays in the same area
- Overview of a project: what waits for a decision, what failed, what runs next, and what AI cost in the month
- Usage of a project and of an organization, with the runs of flows, the calls of APIs and the AI of each period
- The same header in every editor. The name opens a search to go to another thing of the same kind
- Lists of flows, APIs, playgrounds, pages and projects, with a picture of what is inside each one, its last
  runs or calls, search, filters and a menu. Pages change place by dragging or from the menu
- "Describe it" in the screens to create: AI makes the first version of a flow, an API, a playground or a page
- A flow, an API or a playground goes to another project from its menu, and a project can be deleted
- Approvals for people without an account: a page with its own address, that a flow sends. It takes one
  decision, and stops working when the time ends
- Activity: who did what in the organization and when, for owners and admins, with filters and a CSV file.
  Each organization says for how long it stays
- Forms and chats inside other sites, with one line of code. Each one has the list of the sites that can
  show it. The chat is a button in the corner, and the form is as tall as it needs
- The answer of a chat appears while the AI writes it
- Tests of quality for a flow: cases with an input and what a good answer has, written by hand or made
  from a run of the history. Rules and an AI check the answers, and each run says what got better or
  worse than the one before. Nothing outside is called, except the AI
- Copies of a flow: in its project, in another one or in a file, with its sub-flows, APIs, tables and
  collections. A list shows first what is new, what changes and what is missing. To send it again updates
  the copy. No secret leaves the project
- Templates bring what they need: Webhook Idempotent creates its table, and Sub-flow Orchestrator and All Nodes Demo their flows
- AI spending: what each flow, chat, agent and model cost in a month, and a monthly limit for a project
  and for each flow. The pages warn from 80% on, and at the limit no call to a model starts
- The AI hears what is wrong with its answer and corrects it, in flows, pages, playgrounds and APIs: a flow
  that cannot run, code that is refused, an answer without its end. When an API cannot be finished,
  the code that works comes as a partial result, with the reason
- **Test** of an integration tries a text, a tool and an answer with fields, and
  says which one does not work
- LLM providers: each project chooses among more than 50, such as Anthropic, OpenAI, DeepSeek,
  Gemini, Mistral, OpenRouter, Azure, Bedrock and Vertex, or a local server (Ollama, LM Studio,
  vLLM or any OpenAI-compatible address), with any model. A project can keep several and switch
- LLM integrations accept every generation, provider and connection option of ReqLLM, extra
  headers, and the limits and prices of a model that the catalog does not know
- A public page for each API, with its documentation, that you turn on in the Publish tab
- API code reads project env vars with `env("NAME")`. Their values are removed from error messages
- Forms and chats: pages where people start a flow, open to anyone or only to the project
- Approvals, schedules and tables, each with its screens
- A flow reads the headers and the query of the webhook that started it
- A flow that waits for another system knows where the event goes: `{{state.resume_url}}/EVENT`. **Webhook Wait** and a
  run that waits show this address to copy
- Webhooks accept forms without files, and lists
- Webhooks say in JSON what is wrong with a body: 400, 405, 413 and 415. Before, some answers were a page of HTML.
  An input that does not fit answers 422 also in a flow that answers before it runs
- The history of a flow has pages and a filter by status
- Each project chooses for how long to keep its history. The older runs and calls are deleted
- Files: people send photos, PDF and documents in forms and chats, other systems send them to a flow,
  the AI reads them, the HTTP step sends and receives them, and tables keep them. Each project has a
  Files screen, where an address that expires can be created
- Knowledge: collections of documents, from files (PDF, Word, HTML, text), pages and texts, that a flow
  or its AI searches by words and by meaning. The answers in a chat say which documents they used.
  The words need no provider
- Branches of a flow join again: a step can have many steps before it, and runs once with what they gave
- A guide inside the product. It explains every screen, and links to examples that you can run
- The Examples project has forms, chats, tables, a schedule, a failed run and a request that waits
  for approval. It updates itself with each version and keeps the examples that you changed
- Initial open-source release
- Visual flow editor with Drawflow-based drag-and-drop interface
- AI-powered API generation from natural language descriptions
- Playgrounds — interactive sandbox for AI-generated code
- Pages — markdown content editor with AI assistance
- Multi-tenant organizations and projects with role-based access control
- OpenTelemetry tracing, Prometheus metrics, and structured JSON logging

### Changed
- Running a flow by hand has the fields of its Start step, with an example, and says what is wrong next to each one. So do
  the tests of quality and the schedules. Before, it was JSON. What you wrote stays there for the next run
- **Export** in a table writes the rows that the screen shows, with its search, conditions and order
- A CSV can have the names of the columns as people see them, and an error says the line of the spreadsheet
- A step that is added to a flow opens its panel, but not on a phone. The editor shows one panel at a time
- Any status from 200 to 299 is a success for an HTTP step. Before, only 200 and 201, so a 204 was an error
- The headers of an answer are texts, and not lists: `{{input.headers.location}}`
- An error of a call says what the other system answered, and how many times the step tried
- The panel of a step says things in simple words: what the flow receives, what it returns, and times in seconds or minutes
- Each field of a flow shows its rules, if it is required and how to delete it, without a hidden menu
- Run and Activate save the flow first. Before, they used the last saved version and did not say it
- An input that is not valid says why as a form does: "quantity must be at most 100". An error of a save says the name of the step
- A flow opens all on the screen, and so does an execution
- The AI step reads PDF files with every model: one that cannot read them gets their text. It also reads Word files
- When the AI asks to change a table, the approval says how many rows, what they have now and what they will have
- The AI step writes plain text unless you ask for a format, and does not say that something was done when nobody did it
- In the last turn of an AI step no tool runs, because nobody would read what it gives
- In a playground, `Api.call_flow` gives the answer of the flow, and no longer a map with it inside `"output"`
- The docs that the AI writes for an API are short and say only what its code does, with examples of the tests that
  passed. Before, they could invent an address, limits and status codes
- A plan of the AI says what the result will do in plain words, and what the request did not say. You can change its
  text before you approve it, the AI follows your text, and the chat keeps it. The AI that plans knows the tables of the project
- The AI that builds a flow runs it with examples of the request before you see it, and corrects what is wrong.
  It says what it decided when the request did not. Nothing outside is called
- The examples that proved a flow are in **See changes**, and stay as tests in **Quality** when you accept it
- The AI runs the code of a playground before you see it, when it reaches nothing outside, and corrects what stops
- The AI that builds an API first writes examples from the request, and the code must pass them. Before, it wrote the
  tests after the code, and they agreed with its mistakes. The chat also says what the request left open
- A new API needs a key. Turn off "Require API key" to let anyone call it
- The tab Chat of an API is now Code. "Publish this version" brings its code back as a new version
- An accent in a name becomes the plain letter in the address, and a name without letters gets an address too
- Tables, forms, chats and knowledge have the same kind of list: cards that show what is inside, a search, an order
  and a menu with what you can do. A form or a chat asks for its name before it is made
- A sub-flow and the flow that runs after a failure have to be in the same project
- A flow or an API that others in its project use can no longer be moved to another project. Copy it instead
- Anthropic keys saved before this version are removed. Add the provider again in LLM Integrations
- Failures of a provider pause only the LLM integration that has them. `/health/ready` no longer checks it
- The default port is 4010 instead of 4000, which other Phoenix apps also use. Set `PORT=4000` to keep the old one
- Self-hosted by default: `docker compose up -d` runs Blackboex and PostgreSQL with no configuration. Secrets are generated on the first start
- First-run setup is a single form (email, password, organization)
- `APP_URL` sets the public address. HTTPS is enforced only when it is an https URL, so the instance also runs on localhost or a private network
- Email is optional and uses SMTP (`SMTP_HOST`), replacing the Postmark-only `MAILER_API_KEY`. Without it, invitations are shared as links
- Traces are exported only when `OTEL_EXPORTER_OTLP_ENDPOINT` is set
- The development databases moved to `docker-compose.dev.yml`
- Runtime: Erlang/OTP 29.2.1, Elixir 1.20.5 and Node.js 26.15.1
- Updated all Hex and npm dependencies, including Phoenix LiveView 1.2, LetMe 3 and Oban 2.24 (jobs table schema v14)

### Fixed
- The dialogs take the focus, so a person can type at once and the keyboard stays in them
- The env vars say which flows, APIs and playgrounds read each one, also before you delete it
- A copy of a flow says which env vars its code needs in the other project
- The overview shows a failure once, when a flow fails because of a flow inside it
- The times of Usage do not count the time that a run waited for a person or an event
- The bar that formats the text of a page stays after the page is saved
- The address of a link or an image in a page is asked in a dialog of ours, which says when it is not right
- A click in Run or Activate right after a change in a step used the flow without that change
- An active flow could be saved with code that cannot run, and it stopped working for everybody
- The steps Sub-Flow, For Each, Condition and Debug say what went wrong in words, with the item, the field or the flow that failed
- The history goes from a run to the run of the flow inside it, and back
- A person who waits for the answer of a form still gets it after they load the page again
- The lists of flows that send the link of an approval, run after a failure or become a chat only have the ones that can do it
- Times of more than a minute in the history are in minutes, and dates in results are in the time of the person
- An empty list of chats or of forms says how to start from a flow that you have, and a chat only offers the flows that can answer it
- What a person wrote in a chat stays there when the chat closes before they send it
- A form shows all the errors together, also the ones of files, JSON and items of a list, next to each field
- What a person wrote in a form stays there when the flow fails, or when the form closes before they send it
- An optional choice of a form can be cleared
- The answer of a flow shows lists in a form that people can read, and not as JSON
- The address of a published form or chat stays on the screen while you change it
- Searching documents by meaning did not work with any provider: each document stayed in "Trying again"
- The canvas of a flow goes back to where it was after the panel of a step closes
- A row whose file was deleted could not change in any other column
- A click on a step did nothing after its panel was closed
- A whole number in a table was shown with decimals, such as 195.0
- A body of JSON goes with its content type, and a value with quotes or lines does not break it
- A flow or a step that failed shows how long it took
- The selected step stays visible when its panel opens, and a small flow is not shown larger than its size
- The type of a field of a flow did not change in the browser. Neither did the method, the headers and the key in the tester of an API
- What a person wrote in a step went to the other one when they clicked on it
- Changes in the panel of a step did not count as unsaved
- A delay longer than one minute was cut and nobody knew. It can wait for 5 minutes, and more than that is an error
- "Fit to the screen" missed the middle with any zoom that was not 100%
- The link of an execution opened the panel without the data on the canvas
- A code step that nobody wrote gave nothing to the next one. Now the flow stops and says it
- A chat never shows the mark of a source that is not a document, such as `[doc:…]`
- The AI finds what is in a table also when the person writes in another language
- The AI knows the language of the documents, so it finds them at the first search
- A collection says when no provider of the project has the search by meaning
- Data shows an object inside another as lines, and not as JSON
- In a test of quality, the reason of the AI is in the language of the check
- An AI step with fields answers with one call in DeepSeek, and not two
- A call to an AI whose connection closes in the middle is not repeated, because the provider can charge each one
- **Fix with AI** is not there when the flow only lost the AI
- The page of AI spending does not ask for the price of a model that has one
- A published API says so also after a change that the AI did not finish
- The warning of a limit of spending does not push the chat of an API out of the window
- The starters of the chats only suggest what they can answer, and say what they create
- Long texts in the history of a flow are no longer cut, and a text shows as a text
- A name with a hyphen between spaces no longer gives an address with three hyphens
- The buttons of a plan are always on the screen, also in the small panel of a playground, and the chat says when a plan was discarded
- An error in a playground says its line and keeps what the code printed before it, and **Run** always shows the output
- The description of an API that AI made says what it is for, and not the words of the first request, which the public page
  went on showing after a change of the rules. The README does not repeat old rules, or the values of a table
- When the tests of an API do not compile, the AI and the tab **Validation** get the cause and the line. Before, the AI
  tried to correct them without knowing what was wrong
- After you cancel the AI of an API, its chat works again. Before, a reload said that the AI was still working.
  No file that it was writing stays in the list, and no step seems to work
- The AI says when an API cannot do what you ask, such as reading a file of the server, and what to use in its place.
  Before, it could say that the API was ready with its code as it was
- An edit of the AI that could not be applied is corrected, also when the tests pass
- The tests of an API do not get the same example two times
- Accepting a change that the AI explains with a long text no longer closes the editor of an API. The version keeps
  what you asked, whole
- The tab **Run** of a published API works without pasting its key
- The examples of the next changes of an API go to the same file of tests, and not to a new one each time
- The AI reads a plan that you approved whole when you ask for something else after it
- The AI reads the last messages of a conversation. In a long one it read only the first ones
- The AI knows when you rejected a change
- **New conversation** in the editor of an API also starts a new one for the AI, and the chat has all its requests
  after a reload
- The review of a change in an API shows the lines that change in each file, and the files that are new
- A click below the last line of a code editor puts the cursor there
- The example request of an API that the AI builds comes from an example that passed, and not from a guess by the name
  of the field. It stays when you change the code and the fields are the same.
- The docs of an API are written also with a provider that has its own address
- The state of a flow with a field of the type object opens in the editor. Before, it closed the page
- A step that the AI adds is no longer on top of the others
- A request to the AI that was stopped still says so after the page is opened again, and the AI does not take it as a
  request that is waiting
- Messages, pages and answers that talk about HTML, such as `<div>`, show it as text. Before, it disappeared
- A long plan of the AI can be read and approved. Before, its buttons were out of the screen. It is also still there
  after the page is opened again
- **See changes**, in a flow, also says what the AI did and decided. Before, only the chat did, and the panel closes it
- The files of an API can use each other. Before, only the handler knew the other files, and a file that used
  another one failed when it ran
- The tests of an API can put rows in the tables that they use
- The AI that builds does what the approved plan says. Before, it received only the first message
- Long pages, flows and code reach the AI whole, or are refused with the reason. Before, they were cut, and the
  end could be lost
- An answer of the AI that is cut, by its limit or by the connection, is an error and not a result
- The reason of a failure of the AI is a sentence, in the chats and in the steps of flows, also after the page is
  opened again. A wrong key, no credit and a provider that is down are no longer the same
- A call to the AI ends after 3 minutes of silence, and one that took too long is not repeated: it could be paid twice
- The newest Claude models fill fields, write plans and judge answers. They refuse the way that was used before
- An API in one file, as the AI writes a small one, compiles. The AI can also explain a flow with a piece of JSON
- A flow inside another one, or used as a tool by the AI, has 10 minutes. Before, it stopped after 30 seconds or 2
  minutes, with the calls to the AI already paid
- The agents answer in the language of the request
- Claude Opus 5.6 is in the list of models, and new providers. A call always has a cost when the model has a price
- A call to the AI that fails is in the spending. Tests and docs of an API use the prices and the options of the
  integration. Before, they could cost $0 and pass the limit
- A wrong request or key no longer stops an integration for half a minute
- The AI of an API changes only the files that need it, remembers the chat, and cannot touch the API that is
  published before a person accepts
- The tests of an API run the same code as the API. Before, some code worked in one and failed in the other, and
  two runs at the same time could mix
- An API could run a code that was not the one on the screen, after a version was published or the API was
  unpublished
- What was typed in a page or a playground just before leaving is saved
- Long names and texts, and a null character in an address or in a webhook, no longer end in an error page.
  A webhook that is not JSON, or too deep, is refused with the reason
- Errors of a form are sentences, with the numbers in them, also in the first setup and in the sample APIs
- A person with a very long email can register
- The address and the links in the tab Publish and in the public page of an API have the project
- Every time is in the time zone of who reads it. Many were in UTC, and some did not say so
- A module with a name of one letter works in the files of an API, and a file with something else than modules
  is named in the error
- A name that is too long is refused when renaming, and not cut
- An empty file is refused with the reason, in Files and in the import of a table
- A step that is dropped in a flow stays where it was dropped, and not to the left and above
- The code and the Run tab of an API, the assistant of a page, the conversations of a chat and the panels of
  flows, tables and documents fit the screen of a phone
- "Open the screen" in the guide works for the screens of the organization
- What a person types before a page connects is no longer deleted, as in the login on a slow connection
- When the AI fixes the tests of an API, its changes to the code are no longer lost. A run that ends its
  budget keeps what it did
- An API that does not compile answers with a clear error
- The names of the tests that users write no longer use up memory that the server never frees
- A flow that waits for a webhook works when it runs in the background, and a repeated job no
  longer starts it again
- The Examples project gets its updates also when it has a flow with the address of an example
- Agent chats no longer show the end of an answer as code when it arrives all at once
- Long names get a shorter address instead of an error
- The API docs page works without access to the internet
- An invited member without a project lands on the organization instead of a 403 page
- The Revoke button of an API key works
- Playground Run and Save use the code on the screen, also right after typing
- The Run tab no longer reports violations for valid responses
- The Metrics tab counts calls at once instead of after the hourly aggregation
- Sample APIs show their tests as passing, and the HTTP and atom sample playgrounds run
- Borders use the theme color, long organization names stay inside the sidebar, and the account settings page has the standard layout
- AI features use Claude Sonnet 5.6. The previous default model was retired, so every generation failed
- The Docker image could not be built from a clean clone
- API docs, OpenAPI specs and public API pages show the public URL instead of the internal scheme and port
- Published APIs returned 500 on every call behind the real HTTP server; the sandbox now sends the response from the request process
- API calls run with the sandbox memory limit, which was not applied before
- The rate limit configured on an API key is now enforced
- `/orgs/:org_slug` opens the projects of the organization instead of returning 404
- A user-provided regex with catastrophic backtracking no longer crashes flow payload validation
- Markdown that fails to render in the API editor is now escaped instead of shown as raw HTML
- Modals and confirmations are exposed to assistive technology as dialogs, and a confirmation takes the focus
- The JSON of a flow closes with Escape, and not with a click in its text

### Removed
- Settings of a step that did nothing: the output mode of End, and the rules of variables and of the answer
- The command palette of the API editor. Its commands are in the tabs, and Ctrl+S and Ctrl+Enter still work
- The addresses that repeated others: `/apis`, `/flows` and `/api/:org/:api` without the project, and
  `/settings/...` for the numbers, which are in `/usage`. `{{secrets.NAME}}` in flows is now only `{{env.NAME}}`
- Admin panel at `/admin` and the Backpex dependency, with its JS/CSS bundles and `admin_changeset/3` functions
- Unused `langchain` and `earmark` dependencies, and `salad_ui` (its helpers now live in `BlackboexWeb.ComponentHelpers`)
- Plans, plan limits (including the hourly cap on AI generations) and the pricing section
- Plausible analytics tracker
- Marketing home page: `/` opens the login page
- Stripe/billing integration
