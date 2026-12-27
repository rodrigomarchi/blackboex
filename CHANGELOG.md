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
- Backpex admin panel

### Changed
- Runtime: Erlang/OTP 29.2.1, Elixir 1.20.5 and Node.js 26.15.1
- Updated all Hex and npm dependencies, including Phoenix LiveView 1.2, Backpex 0.25, LetMe 3 and Oban 2.24 (jobs table schema v14)

### Fixed
- A user-provided regex with catastrophic backtracking no longer crashes flow payload validation
- Markdown that fails to render in the API editor is now escaped instead of shown as raw HTML
- Deleting a resource in the sidebar no longer leaves the current page when an org or project slug merely contains the resource slug
- Modals are exposed to assistive technology as dialogs
- Admin sidebar no longer links to removed billing pages, and "Conversations" opens the right page

### Removed
- Unused `langchain` and `earmark` dependencies, and `salad_ui` (its helpers now live in `BlackboexWeb.ComponentHelpers`)
- Stripe/billing integration (removed for open-source release)
