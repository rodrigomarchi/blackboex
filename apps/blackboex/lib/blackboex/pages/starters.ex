defmodule Blackboex.Pages.Starters do
  @moduledoc "The pages that a person can start from, with their sections ready to fill in."

  @type t :: %{
          id: String.t(),
          name: String.t(),
          description: String.t(),
          icon: String.t(),
          color: String.t(),
          content: String.t()
        }

  @starters [
    %{
      id: "meeting",
      name: "Meeting notes",
      description: "What was said, what was decided and who does what",
      icon: "hero-users",
      color: "accent-sky",
      content: """
      # Meeting notes

      **When:**
      **Who was there:**

      ## What we talked about

      1.
      2.

      ## What we decided

      -

      ## Next steps

      - [ ] What, who, and until when
      """
    },
    %{
      id: "plan",
      name: "Project plan",
      description: "The goal, the steps and what can go wrong",
      icon: "hero-flag",
      color: "accent-violet",
      content: """
      # Project plan

      ## Goal

      What is different when this is done, in one sentence.

      ## How we know that it worked

      -

      ## Steps

      | Step | Who | Until |
      | --- | --- | --- |
      |  |  |  |

      ## What can go wrong

      -
      """
    },
    %{
      id: "how-to",
      name: "How to",
      description: "The steps of a task, for who does it for the first time",
      icon: "hero-wrench-screwdriver",
      color: "accent-amber",
      content: """
      # How to do it

      **For who:**
      **How long it takes:**

      ## Before you start

      -

      ## Steps

      1. First,
      2. Then,
      3. At the end,

      ## If something goes wrong

      | What you see | What to do |
      | --- | --- |
      |  |  |
      """
    },
    %{
      id: "decision",
      name: "Decision",
      description: "What was chosen, and why, for who asks in a year",
      icon: "hero-scale",
      color: "accent-emerald",
      content: """
      # Decision

      **Date:**
      **Who decided:**

      ## The question

      ## The options

      1. **First option.** What is good and what is bad.
      2. **Second option.** What is good and what is bad.

      ## What we chose, and why

      ## When to look at it again
      """
    },
    %{
      id: "questions",
      name: "Questions and answers",
      description: "What people always ask. A chat can answer from it",
      icon: "hero-question-mark-circle",
      color: "accent-rose",
      content: """
      # Questions and answers

      ## First question?

      The answer, in one or two sentences.

      ## Second question?

      The answer, in one or two sentences.
      """
    }
  ]

  @spec all() :: [t()]
  def all, do: @starters

  @spec get(String.t()) :: t() | nil
  def get(id), do: Enum.find(@starters, &(&1.id == id))
end
