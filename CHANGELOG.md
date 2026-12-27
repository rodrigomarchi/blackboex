# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Initial open-source release
- Visual flow editor with Drawflow-based drag-and-drop interface
- AI-powered API generation from natural language descriptions
- Playgrounds — interactive sandbox for AI-generated code
- Pages — markdown content editor with AI assistance
- Multi-tenant organizations and projects with role-based access control
- OpenTelemetry tracing, Prometheus metrics, and structured JSON logging

### Changed
- Runtime: Erlang/OTP 29.2.1, Elixir 1.20.5 and Node.js 26.15.1
- Updated all Hex and npm dependencies, including Phoenix LiveView 1.2, LetMe 3 and Oban 2.24 (jobs table schema v14)

### Fixed
- Published APIs returned 500 on every call behind the real HTTP server; the sandbox now sends the response from the request process
- API calls run with the sandbox memory limit, which was not applied before
- The rate limit configured on an API key is now enforced
- `/orgs/:org_slug` opens the organization dashboard instead of returning 404
- A user-provided regex with catastrophic backtracking no longer crashes flow payload validation
- Markdown that fails to render in the API editor is now escaped instead of shown as raw HTML
- Deleting a resource in the sidebar no longer leaves the current page when an org or project slug merely contains the resource slug
- Modals are exposed to assistive technology as dialogs

### Removed
- Admin panel at `/admin` and the Backpex dependency, with its JS/CSS bundles and `admin_changeset/3` functions
- Unused `langchain` and `earmark` dependencies, and `salad_ui` (its helpers now live in `BlackboexWeb.ComponentHelpers`)
- Stripe/billing integration (removed for open-source release)
