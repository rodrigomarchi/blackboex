A schedule starts a flow at the times that you choose, with the input that you give it.

## Try it

[Schedules]({{screen:/schedules}}) has one for [API Status Checker]({{flow:api_status_checker}}), every 15 minutes. It is paused, so it calls nothing until you turn it on. Use the button **Run now** to see it work once.

## Create one

1. Choose **New schedule**, or start from one of the suggestions.
2. Pick the flow.
3. Say how often: every few minutes, every hour, on some days of the week or of the month. If you know cron, you can write the expression.
4. Choose the **Time zone**. The time follows daylight saving.
5. Give the **Input**, when the flow needs one.

On the right, **Next runs** shows the exact times before you save.

The flow also receives `scheduled_at`, the time when it was meant to run.

## Good to know

- The flow must be active. A schedule of a draft waits.
- When the server is off at the time of a run, it runs when the server is back. Many missed runs count as one.
- A flow can have many schedules, each with its input. They are also in **Automation**, in the editor of the flow.
- To know when a run fails, choose [a flow for failures]({{page:flow_repair}}).
