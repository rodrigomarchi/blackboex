When a flow fails, you see where and why, and you can continue without starting over.

## Try it

[Advanced Features]({{flow:advanced_features}}) came with a run that failed: it asks for an email, and got none.

1. Open it and choose **History**. Open the run with the error.
2. See each step, with what it received and returned. The last one says what went wrong.

## Find the run

**History** has the last runs first, 25 in each page. Click **Failed**, **Waiting** or **Running** to see only those: each one says how many there are. The address keeps your choice, so you can send it to somebody of the project.

A project keeps its runs for 90 days, unless you [choose another time]({{page:people}}).

## What you can do

### Run it again

**Run again** uses the flow as it is saved now, and does not repeat the steps that already worked. **Run again from here** starts at the step that you choose.

### Test one step

**Test this step** runs only that step, with what it received that time and the settings as they are now, even before you save.

> [!WARNING]
> The test of a step that acts outside, such as an HTTP Request, does it for real. The screen says so before.

### Let the AI fix it

**Fix with AI** reads the error and proposes a change. You see what changes and can test it with the input that failed. The test uses the answers that other systems already gave, and asks you before it calls one of them. Nothing changes until you accept.

The button is not there when the AI step got no answer, for example because of a limit of spending. The flow has nothing to repair: solve that, and run it again.

### Go back

**Versions** has the flow after every save, who changed it, and what changed. **Go back to this version** brings one back, as a new version.

## Be warned when it fails

In **Automation**, under **When it fails**, choose a flow to run. It receives the name of the flow that failed, the step, the error and the input.

[Failure Alert]({{flow:failure_alert}}) is one of these, and Advanced Features uses it. It writes the text of the alert. To send it to your team, add an HTTP Request step with the address of your messaging system.

```mermaid
flowchart LR
  a[Advanced Features] -->|fails| b[Failure Alert]
  b --> c[Your team]
```
