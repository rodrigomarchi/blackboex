defmodule BlackboexWeb.Router do
  use BlackboexWeb, :router

  import BlackboexWeb.UserAuth

  # Scripts come only from our own files, so injected markup cannot run code. Components
  # need inline styles, and pages can show images from any https address.
  @security_headers %{
    "content-security-policy" =>
      "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; \
      img-src 'self' data: blob: https:; font-src 'self' data:; connect-src 'self'; \
      object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'self'"
  }

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {BlackboexWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers, @security_headers
    plug :fetch_current_scope_for_user
    plug BlackboexWeb.Plugs.RequireSetup
  end

  # Public pages inside other sites. No session: whoever opens them is nobody here
  pipeline :embed do
    plug :accepts, ["html"]
    plug :put_root_layout, html: {BlackboexWeb.Layouts, :embed}
    plug :put_secure_browser_headers, @security_headers
    plug BlackboexWeb.Plugs.EmbedSites
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :set_organization_from_url do
    plug BlackboexWeb.Plugs.SetOrganizationFromUrl
  end

  pipeline :set_project_from_url do
    plug BlackboexWeb.Plugs.SetProjectFromUrl
  end

  scope "/", BlackboexWeb do
    pipe_through :browser

    get "/", PageController, :home
  end

  # Public API landing pages — no auth required
  scope "/p", BlackboexWeb do
    pipe_through :browser
    get "/:org_slug/:project_slug/:api_slug", PublicApiController, :show
  end

  # Forms and chats for people. One that is only for the project asks the person to log in
  scope "/", BlackboexWeb do
    pipe_through :browser

    live_session :public_interface,
      layout: {BlackboexWeb.Layouts, :public},
      on_mount: [{BlackboexWeb.UserAuth, :mount_current_scope}] do
      live "/f/:token", PublicLive.Form, :show
      live "/c/:token", PublicLive.Chat, :show
      live "/a/:token", PublicLive.Approval, :show
    end

    get "/f/:token/log-in", PublicInterfaceController, :form
    get "/c/:token/log-in", PublicInterfaceController, :chat

    get "/files/:id", FileController, :show
    get "/d/:token", FileController, :shared
  end

  scope "/embed", BlackboexWeb do
    pipe_through :embed

    live_session :embed,
      layout: {BlackboexWeb.Layouts, :public},
      root_layout: {BlackboexWeb.Layouts, :embed} do
      live "/f/:token", PublicLive.Form, :embed
      live "/c/:token", PublicLive.Chat, :embed
    end

    get "/:token/site", EmbedController, :site
  end

  scope "/embed", BlackboexWeb do
    pipe_through :api
    get "/:token", EmbedController, :show
  end

  # Flow webhooks — public, no auth, no CSRF
  scope "/webhooks", BlackboexWeb do
    pipe_through :api
    post "/flows/:org_id/:project_id/:flow_slug", FlowWebhookController, :execute

    get "/flows/:org_id/:project_id/:flow_slug/executions/:execution_id",
        FlowWebhookController,
        :show_execution

    post "/flows/:org_id/:project_id/:flow_slug/executions/:execution_id/resume/:event_type",
         FlowWebhookController,
         :resume
  end

  # Dynamic API routing — forwards all /api/* requests to the DynamicApiRouter
  scope "/api" do
    pipe_through :api
    forward "/", BlackboexWeb.Plugs.DynamicApiRouter
  end

  # Enable LiveDashboard in development
  if Application.compile_env(:blackboex_web, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    # These pages have inline scripts, which run only with the nonce of the response
    pipeline :dev_tools do
      plug BlackboexWeb.Plugs.ScriptNonce
    end

    scope "/dev" do
      pipe_through [:browser, :dev_tools]

      live_dashboard "/dashboard",
        metrics: BlackboexWeb.Telemetry,
        csp_nonce_assign_key: :script_csp_nonce

      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end

    scope "/showcase", BlackboexWeb do
      pipe_through :browser

      live_session :showcase, layout: {BlackboexWeb.Layouts, :showcase} do
        live "/", ShowcaseLive, :index
        live "/:section", ShowcaseLive, :show
      end
    end
  end

  ## Org-scoped routes: /orgs/:org_slug/...

  scope "/orgs/:org_slug", BlackboexWeb do
    pipe_through [
      :browser,
      :require_authenticated_user,
      :set_organization_from_url
    ]

    live_session :org_scoped,
      layout: {BlackboexWeb.Layouts, :app},
      on_mount: [
        {BlackboexWeb.UserAuth, :require_authenticated},
        {BlackboexWeb.Hooks.SetOrganizationFromUrl, :default},
        {BlackboexWeb.Hooks.SetPreferredProject, :default},
        {BlackboexWeb.Hooks.AuthorizeEvents, :default},
        {BlackboexWeb.Hooks.TrackCurrentPath, :default},
        {BlackboexWeb.Hooks.TrackLastVisited, :default}
      ] do
      live "/", OrgSettingsLive, :dashboard
      live "/settings/apis", OrgSettingsLive, :apis
      live "/settings/flows", OrgSettingsLive, :flows
      live "/settings/spending", OrgSettingsLive, :spending
      live "/settings/general", OrgSettingsLive, :general
      live "/members", OrgMemberLive.Index, :index
      live "/activity", ActivityLive, :index
      live "/projects", ProjectLive.Index, :index
      live "/projects/new", StartLive, :projects
    end

    get "/guide", GuideController, :show
    get "/activity/export", ActivityController, :export
  end

  ## Project-scoped routes: /orgs/:org_slug/projects/:project_slug/...

  scope "/orgs/:org_slug/projects/:project_slug", BlackboexWeb do
    pipe_through [
      :browser,
      :require_authenticated_user,
      :set_organization_from_url,
      :set_project_from_url
    ]

    live_session :project_scoped,
      layout: {BlackboexWeb.Layouts, :app},
      on_mount: [
        {BlackboexWeb.UserAuth, :require_authenticated},
        {BlackboexWeb.Hooks.SetOrganizationFromUrl, :default},
        {BlackboexWeb.Hooks.SetProjectFromUrl, :default},
        {BlackboexWeb.Hooks.AuthorizeEvents, :default},
        {BlackboexWeb.Hooks.TrackCurrentPath, :default},
        {BlackboexWeb.Hooks.PendingApprovals, :default},
        {BlackboexWeb.Hooks.SpendingWarnings, :default},
        {BlackboexWeb.Hooks.TrackLastVisited, :default}
      ] do
      live "/", ProjectSettingsLive, :dashboard
      live "/settings/apis", ProjectSettingsLive, :apis
      live "/settings/flows", ProjectSettingsLive, :flows
      live "/settings/spending", ProjectSettingsLive, :spending
      live "/settings/general", ProjectSettingsLive, :general
      live "/apis", ApiLive.Index, :index
      live "/apis/new", StartLive, :apis
      live "/apis/new/:from", StartLive, :apis
      live "/flows", FlowLive.Index, :index
      live "/flows/new", StartLive, :flows
      live "/flows/new/:from", StartLive, :flows
      live "/flows/import", FlowLive.Import, :import
      live "/flows/:id/copy", FlowLive.Copy, :copy
      live "/flows/:id/quality", FlowLive.Quality, :index
      live "/flows/:id/quality/new", FlowLive.QualityCase, :new
      live "/flows/:id/quality/:case_id", FlowLive.QualityCase, :edit
      live "/approvals", ApprovalLive.Index, :index
      live "/schedules", ScheduleLive.Index, :index
      live "/schedules/new", ScheduleLive.Edit, :new
      live "/schedules/:id/edit", ScheduleLive.Edit, :edit
      live "/forms", InterfaceLive.Index, :forms
      live "/forms/new", StartLive, :forms
      live "/forms/new/:from", StartLive, :forms
      live "/forms/:id", InterfaceLive.Edit, :form
      live "/forms/:id/answers", InterfaceLive.Answers, :form
      live "/chats", InterfaceLive.Index, :chats
      live "/chats/new", StartLive, :chats
      live "/chats/new/:from", StartLive, :chats
      live "/chats/:id", InterfaceLive.Edit, :chat
      live "/chats/:id/conversations", InterfaceLive.Conversations, :chat
      live "/tables", TableLive.Index, :index
      live "/tables/new", StartLive, :tables
      live "/tables/new/:from", TableLive.Edit, :new
      live "/tables/:id", TableLive.Show, :show
      live "/tables/:id/columns", TableLive.Edit, :edit
      live "/knowledge", KnowledgeLive.Index, :index
      live "/knowledge/new", StartLive, :knowledge
      live "/knowledge/new/:from", KnowledgeLive.Edit, :new
      live "/knowledge/:id", KnowledgeLive.Show, :show
      live "/knowledge/:id/settings", KnowledgeLive.Edit, :edit
      live "/files", FileLive.Index, :index
      live "/pages", PageLive.Index, :index
      live "/pages/new", StartLive, :pages
      live "/pages/new/:from", StartLive, :pages
      live "/pages/:page_slug", PageLive.Show, :show
      live "/playgrounds", PlaygroundLive.Index, :index
      live "/playgrounds/new", StartLive, :playgrounds
      live "/playgrounds/new/:from", StartLive, :playgrounds
      live "/api-keys", ProjectLive.ApiKeys, :index
      live "/api-keys/:id", ProjectLive.ApiKeyShow, :show
      live "/env-vars", ProjectLive.EnvVars, :index
      live "/integrations", ProjectLive.LlmIntegrations, :index
      live "/members", ProjectMemberLive.Index, :index
    end

    live_session :project_editor,
      layout: {BlackboexWeb.Layouts, :editor},
      on_mount: [
        {BlackboexWeb.UserAuth, :require_authenticated},
        {BlackboexWeb.Hooks.SetOrganizationFromUrl, :default},
        {BlackboexWeb.Hooks.SetProjectFromUrl, :default},
        {BlackboexWeb.Hooks.AuthorizeEvents, :default},
        {BlackboexWeb.Hooks.TrackCurrentPath, :default},
        {BlackboexWeb.Hooks.PendingApprovals, :default},
        {BlackboexWeb.Hooks.SpendingWarnings, :default},
        {BlackboexWeb.Hooks.TrackLastVisited, :default}
      ] do
      live "/apis/:api_slug/edit/chat", ApiLive.Edit.ChatLive
      live "/apis/:api_slug/edit/validation", ApiLive.Edit.ValidationLive
      live "/apis/:api_slug/edit/run", ApiLive.Edit.RunLive
      live "/apis/:api_slug/edit/metrics", ApiLive.Edit.MetricsLive
      live "/apis/:api_slug/edit/publish", ApiLive.Edit.PublishLive
      live "/apis/:api_slug/edit/info", ApiLive.Edit.InfoLive
      live "/pages/:page_slug/edit", PageLive.Edit, :edit
      live "/playgrounds/:playground_slug/edit", PlaygroundLive.Edit, :edit
      live "/flows/:id/edit", FlowLive.Edit, :edit
    end

    get "/tables/:id/export", TableController, :export
  end

  ## Authentication routes

  scope "/", BlackboexWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      layout: {BlackboexWeb.Layouts, :app},
      on_mount: [
        {BlackboexWeb.UserAuth, :require_authenticated},
        {BlackboexWeb.Hooks.SetPreferredProject, :default},
        {BlackboexWeb.Hooks.TrackCurrentPath, :default}
      ] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/two-steps", UserLive.TwoSteps, :show
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  scope "/", BlackboexWeb do
    pipe_through [:browser]

    live_session :current_user,
      layout: {BlackboexWeb.Layouts, :auth},
      on_mount: [{BlackboexWeb.UserAuth, :mount_current_scope}] do
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/code", UserLive.LoginCode, :show
      live "/users/log-in/:token", UserLive.Confirmation, :new
      live "/invitations/:token", InvitationLive.Accept, :show
    end

    post "/users/log-in", UserSessionController, :create
    post "/users/log-in/code", UserSessionController, :check_code
    delete "/users/log-out", UserSessionController, :delete
  end

  ## First-run setup

  scope "/setup", BlackboexWeb do
    pipe_through :browser

    live_session :setup,
      layout: {BlackboexWeb.Layouts, :auth},
      on_mount: [{BlackboexWeb.UserAuth, :mount_current_scope}] do
      live "/", SetupLive, :wizard
    end

    get "/finish", SetupController, :finish
  end
end
