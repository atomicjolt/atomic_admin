# About endpoint — design

## Intent

When debugging, see which versions each backend is running. Each host app decides what else is
worth showing; the gem only supplies the common values.

**Non-goals:** health checks, uptime, anything Skipper acts on automatically. Version-based
feature detection in Skipper may use this later, but isn't part of this change.

## Approaches

1. **A dedicated `GET /api/admin/v1/about` (chosen).** Backend-wide, so it doesn't belong to any
   application or instance response.
2. Fold the values into an existing response (e.g. `interactions`). Rejected: those are scoped to
   an application or instance, and the about values describe the whole backend.

## Gem (atomic_admin, stays 2.5.0)

Configuration, both optional:

```ruby
AtomicAdmin.configure do |config|
  config.app_version = "27.01.3"
  config.about do |info|
    info.merge("Commit" => ENV["GIT_SHA"])
  end
end
```

- `AtomicAdmin.app_version`: a `mattr_accessor`, default `nil`.
- `AtomicAdmin.about(&block)`: stores the block. Called more than once, the blocks run in order,
  each getting the previous result (my call: lets an engine and the app both add values).
- `AtomicAdmin.about_info` builds the list:
  - Defaults, in this order: `"atomic_admin Version" => AtomicAdmin::VERSION`,
    `"App Version" => app_version` (left out when nil), `"Rails Version" => Rails.version`,
    `"Ruby Version" => RUBY_VERSION`, `"Environment" => Rails.env`.
  - Each block gets that hash and returns the hash to show, so it can add, override or remove
    values.
  - Entries with a nil value are dropped; values are sent as strings.
- `AtomicAdmin::V1::AboutController < AdminController` (so it requires the admin JWT, like every
  other gem endpoint), `show` renders `{ about: [{ label:, value: }, ...] }`. A list, so the order
  the app chose survives.
- Route: `get :about, to: "about#show"` inside `namespace :v1`, giving `/api/admin/v1/about`.
- Docs: a short section in the README (or a new doc) showing `app_version` and `about`.

## Skipper

- Proxy: `Api::V1::AboutController < Api::V1::BackendResourceController`, `namespace "about"`,
  `guard :show, :read` (anyone with access to the backend; no new permission). Route
  `GET /api/v1/backends/:backend_id/about`. The builder picks whether it reuses
  `BackendResourceController#show` or a small `show` of its own; the remote path has no id.
- Frontend:
  - An "About" link after Platforms in `BackendResourcesNavigation`.
  - Route `:backendSlug/about` → an `About` page.
  - The page shows a card with a two-column list of label and value, built from atomic-elements
    components.
  - A backend without the endpoint (404, atomic_admin < 2.5) shows "This backend doesn't report
    version info yet." instead of an error.

## Left to the builder

- Exact atomic-elements components for the label/value list (check the storybook docs).
- The API hook's name and where it lives, following Skipper's existing query hooks.
