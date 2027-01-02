defmodule Blackboex.InterfacesTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.Approvals
  alias Blackboex.Files
  alias Blackboex.Files.Upload
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Knowledge
  alias Blackboex.Tables

  defp by_token(form), do: Interfaces.get_by_token(form.token, form.kind)

  describe "create/3" do
    test "a flow has only one form, with its name" do
      flow = flow_fixture(%{name: "Sign up"})
      assert {:ok, form} = Interfaces.create(flow, "form")
      assert %{title: "Sign up", published: false, access: "public"} = form
      assert byte_size(form.token) == 16
      assert {:ok, %{id: id}} = Interfaces.create(flow, "form", %{title: "Other"})
      assert id == form.id
    end

    test "rejects what is not valid" do
      form = form_fixture(%{published: false})

      assert {:error, changeset} =
               Interfaces.update(form, %{
                 title: "",
                 color: "pink",
                 look: "blue",
                 access: "all",
                 hourly_limit: 0,
                 ending: "x"
               })

      assert %{title: [_], color: [_], look: [_], access: [_], hourly_limit: [_], ending: [_]} =
               errors_on(changeset)
    end
  end

  describe "get/3" do
    test "finds only the ones of the project" do
      form = form_fixture()
      assert Interfaces.get(form.flow.project_id, "form", form.id).id == form.id
      assert Interfaces.get(project_fixture().id, "form", form.id) == nil
      assert Interfaces.get(form.flow.project_id, "form", "x") == nil
      assert [%{flow: %{name: _}}] = Interfaces.list(form.flow.project_id, "form")
    end
  end

  describe "publish/1" do
    test "activates the flow, and the form closes with either of them" do
      form = form_fixture(%{published: false})
      refute Interfaces.open?(form)

      assert {:ok, form} = Interfaces.publish(form)
      assert form.flow.status == "active"
      assert Interfaces.open?(form)

      {:ok, _flow} = Flows.deactivate_flow(form.flow)
      refute Interfaces.open?(by_token(form))
    end

    test "says why the flow cannot run" do
      form = form_fixture(%{published: false, flow: flow_fixture()})
      assert {:error, reason} = Interfaces.publish(form)
      assert is_binary(reason)
      refute Repo.reload!(form).published
    end
  end

  describe "submit/3" do
    test "starts the flow, and the answer is of this form" do
      form = by_token(form_fixture())

      assert {:ok, %{execution_id: id}} =
               Interfaces.submit(form, %{"name" => "Ana", "age" => "31"}, nil)

      assert [%{id: ^id, input: %{"name" => "Ana", "age" => 31}} = answer] =
               Interfaces.list_answers(form)

      assert Interfaces.get_answer(form, id).id == id
      assert Interfaces.get_answer(form_fixture(), id) == nil
      assert Interfaces.get_answer(form, "x") == nil

      assert Interfaces.answer_values(Interfaces.fields(form), answer) ==
               %{"name" => "Ana", "email" => nil, "age" => 31}

      assert Interfaces.result(form, id) == :running
      FlowExecutor.execute(id)
      assert {:done, %{"name" => "Ana"}} = Interfaces.result(form, id)
    end

    test "saves the files of the answer, and only when all of it is right" do
      schema = [
        %{"name" => "who", "type" => "string", "required" => true},
        %{
          "name" => "receipt",
          "type" => "file",
          "required" => true,
          "constraints" => %{"kinds" => ["image", "pdf"]}
        },
        %{
          "name" => "others",
          "type" => "array",
          "required" => false,
          "constraints" => %{"item_type" => "file", "max_items" => 2}
        }
      ]

      form = by_token(form_fixture(%{payload_schema: schema}))
      project_id = form.flow.project_id

      assert [_who, %{type: "file", kinds: ["image", "pdf"], max_files: 1}, others] =
               Interfaces.fields(form)

      assert %{type: "files", max_files: 2} = others

      photo = %Upload{name: "photo.png", content: png()}
      note = %Upload{name: "a.txt", content: "a"}
      submit = &Interfaces.submit(form, &1, nil)

      assert {:error, {:fields, %{"who" => "is required"}}} = submit.(%{"receipt" => [photo]})

      assert {:error, {:fields, %{"receipt" => "must be an image or a PDF"}}} =
               submit.(%{"who" => "Ana", "receipt" => [note]})

      assert {:error, {:fields, %{"others" => "can have at most 2 files"}}} =
               submit.(%{"who" => "Ana", "receipt" => [photo], "others" => [note, note, note]})

      # What a browser can invent
      known = file_fixture(%{project: form.flow.project})
      forged = %{"who" => "Ana", "receipt" => Files.reference(known)}
      assert {:error, {:fields, %{"receipt" => "must be a file"}}} = submit.(forged)
      assert [%{id: id}] = Files.list(project_id)
      assert id == known.id

      assert {:ok, _started} =
               submit.(%{"who" => "Ana", "receipt" => [photo], "others" => [note]})

      assert [%{input: input}] = Interfaces.list_answers(form)
      assert %{"receipt" => %{"type" => "image/png"}, "others" => [%{"name" => "a.txt"}]} = input
      assert Files.missing(project_id, input) == []
      assert %{source: "form"} = Files.get(project_id, input["receipt"]["file_id"])
    end

    test "does not start with wrong answers" do
      form = by_token(form_fixture())

      assert {:error, {:fields, %{"name" => "is required"}}} = Interfaces.submit(form, %{}, nil)
      assert Interfaces.list_answers(form) == []
    end

    test "does not start when it closed after the page opened" do
      form = by_token(form_fixture())
      {:ok, _form} = Interfaces.unpublish(form)
      assert {:error, :closed} = Interfaces.submit(form, %{"name" => "Ana"}, nil)
    end

    test "a public form has a limit in each hour" do
      form = by_token(form_fixture(%{hourly_limit: 2}))
      send = fn -> Interfaces.submit(form, %{"name" => "Ana"}, nil) end

      assert {:ok, _} = send.()
      assert {:ok, %{execution_id: id}} = send.()
      assert {:error, :limit} = send.()

      old = DateTime.add(DateTime.utc_now(), -61, :minute)
      Repo.update!(Ecto.Changeset.change(FlowExecutions.get_execution(id), inserted_at: old))
      assert {:ok, _} = send.()
    end
  end

  describe "a form for the project" do
    setup do
      {user, org} = user_and_org_fixture()
      project = project_fixture(%{user: user, org: org})

      form =
        form_fixture(%{
          user: user,
          org: org,
          project: project,
          access: "project",
          hourly_limit: 1
        })

      %{form: by_token(form), owner: user, org: org, project: project}
    end

    test "only who sees the project can open it", ctx do
      member = user_fixture()
      org_member_fixture(%{org: ctx.org, user: member, role: :member})

      refute Interfaces.allowed?(ctx.form, nil)
      refute Interfaces.allowed?(ctx.form, user_fixture())
      refute Interfaces.allowed?(ctx.form, member)
      assert Interfaces.allowed?(ctx.form, ctx.owner)

      project_membership_fixture(%{project: ctx.project, user: member, role: :viewer})
      assert Interfaces.allowed?(ctx.form, member)
      assert {:error, :closed} = Interfaces.submit(ctx.form, %{"name" => "Ana"}, user_fixture())
    end

    test "the flow knows who answered, and there is no limit", ctx do
      for _ <- 1..2,
          do: assert({:ok, _} = Interfaces.submit(ctx.form, %{"name" => "Ana"}, ctx.owner))

      email = ctx.owner.email
      assert [%{input: %{"submitted_by" => ^email}}, _] = Interfaces.list_answers(ctx.form)
    end
  end

  test "use_counts/2 has the total and each day" do
    form = by_token(form_fixture())
    empty = form_fixture()

    for days <- [0, 0, 2, 30] do
      {:ok, %{execution_id: id}} = Interfaces.submit(form, %{"name" => "Ana"}, nil)
      time = DateTime.add(DateTime.utc_now(), -days, :day)
      Repo.update!(Ecto.Changeset.change(FlowExecutions.get_execution(id), inserted_at: time))
    end

    counts = Interfaces.use_counts([form, empty], 4)
    assert counts[form.id] == %{total: 4, days: [0, 1, 0, 2]}
    assert counts[empty.id] == %{total: 0, days: [0, 0, 0, 0]}
  end

  describe "create_from_starter/3" do
    setup do
      {user, org} = user_and_org_fixture()
      %{user: user, project: project_fixture(%{user: user, org: org})}
    end

    test "every one with a table publishes and saves its answers in it", ctx do
      starters = Enum.filter(Interfaces.starters("form"), & &1[:table])

      for starter <- starters do
        assert {:ok, form} =
                 Interfaces.create_from_starter(ctx.project, ctx.user, "form", starter.id)

        assert {:ok, form} = Interfaces.publish(form)

        values =
          for {name, type, _required, options} <- starter.fields, into: %{} do
            {name,
             %{
               "number" => "2",
               "count" => "2",
               "email" => "ana@example.com",
               "date" => "2026-12-04",
               "choice" => List.first(options),
               "file" => [%Upload{name: "a.png", content: png()}]
             }[type] || "Some text"}
          end

        assert {:ok, %{execution_id: id}} =
                 form |> by_token() |> Interfaces.submit(values, ctx.user)

        FlowExecutor.execute(id)

        assert Interfaces.result(form, id) == :waiting or
                 match?({:done, _}, Interfaces.result(form, id))
      end

      counts = Tables.row_counts(ctx.project.id)
      assert map_size(counts) == length(starters)
      assert Enum.all?(counts, fn {_table, count} -> count == 1 end)
    end

    test "the one of documents answers with what they say", ctx do
      {:ok, form} = Interfaces.create_from_starter(ctx.project, ctx.user, "form", "search")
      {:ok, form} = Interfaces.publish(form)
      assert [{%{name: "Rules of the team"} = collection, 3}] = Interfaces.collections(form)
      assert Interfaces.tables(form) == []
      for document <- Knowledge.list_documents(collection.id), do: Knowledge.index(document.id)

      ask = fn question ->
        {:ok, %{execution_id: id}} =
          form |> by_token() |> Interfaces.submit(%{"question" => question}, ctx.user)

        FlowExecutor.execute(id)
        {:done, answer} = Interfaces.result(form, id)
        answer
      end

      assert ask.("How many days of holiday do I have?") =~ "Each person has 25 days a year."
      assert ask.("zebra") =~ "The documents say nothing about it."
    end

    test "the approval changes the status of the request", ctx do
      {:ok, form} = Interfaces.create_from_starter(ctx.project, ctx.user, "form", "request")
      {:ok, form} = Interfaces.publish(form)
      values = %{"title" => "Chair", "kind" => "Purchase", "reason" => "Broken"}

      {:ok, %{execution_id: id}} = form |> by_token() |> Interfaces.submit(values, ctx.user)
      FlowExecutor.execute(id)
      table = Tables.get_by_slug(ctx.project.id, "requests")
      assert {:ok, [%{data: %{"status" => "Waiting"}}]} = Tables.list_rows(table)

      [approval] = Approvals.list_pending(ctx.project.id)
      assert approval.title == "Purchase: Chair"
      {:ok, _} = Approvals.decide(approval, ctx.user, :approved, %{})
      FlowExecutor.execute(id)
      assert {:ok, [%{data: %{"status" => "Approved"}}]} = Tables.list_rows(table)
    end

    test "gives another name to a table that exists", ctx do
      {:ok, _} = Interfaces.create_from_starter(ctx.project, ctx.user, "form", "contact")
      {:ok, _} = Interfaces.create_from_starter(ctx.project, ctx.user, "form", "contact")

      assert ctx.project.id |> Tables.list() |> Enum.map(& &1.name) |> Enum.sort() ==
               ["Messages", "Messages 2"]

      for form <- Interfaces.list(ctx.project.id, "form"),
          do: assert([{%{name: "Messages" <> _}, 0}] = Interfaces.tables(form))

      assert Interfaces.tables(form_fixture()) == []

      assert {:error, :not_found} =
               Interfaces.create_from_starter(ctx.project, ctx.user, "form", "nothing")
    end
  end

  describe "sites" do
    test "keeps only the address, also of a page that somebody pastes" do
      sites = [
        " Shop.example ",
        "https://shop.example/a?b=1",
        "http://localhost:3000",
        "*.a.example",
        ""
      ]

      {:ok, form} = Interfaces.update(form_fixture(), %{sites: sites})

      assert form.sites == [
               "https://shop.example",
               "http://localhost:3000",
               "https://*.a.example"
             ]
    end

    test "refuses what is not an address, or could change the header" do
      form = form_fixture()

      for site <- [
            "not a site",
            "ftp://a.example",
            "https://a.example; script-src *",
            "*",
            "https://"
          ] do
        assert {:error, changeset} = Interfaces.update(form, %{sites: [site]})
        assert %{sites: [message]} = errors_on(changeset)
        assert message =~ "is not the address of a site"
      end

      too_many = for n <- 1..21, do: "a#{n}.example"
      assert {:error, _changeset} = Interfaces.update(form, %{sites: too_many})
    end

    test "says which ones can show it" do
      page = %Interface{access: "public", sites: ["https://shop.example", "https://*.a.example"]}
      assert Interfaces.shows_in?(page, "https://shop.example")
      assert Interfaces.shows_in?(page, "https://www.a.example")

      for origin <- ~w(http://shop.example https://a.example https://xa.example null) do
        refute Interfaces.shows_in?(page, origin)
      end

      refute Interfaces.shows_in?(%{page | access: "project"}, "https://shop.example")
    end
  end
end
