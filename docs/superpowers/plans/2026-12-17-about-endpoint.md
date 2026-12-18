# About Endpoint Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each backend reports its versions at `GET /api/admin/v1/about`, and Skipper shows them on a per-backend About tab.

**Architecture:** The gem builds an ordered label → value list from defaults plus host `about` blocks, and serves it from a new admin controller. Skipper proxies it with a guarded controller and renders it on a new route beside LTI Tools / Sites / Platforms.

**Tech Stack:** Rails engine (Minitest, `bin/rails test`), Skipper Rails (RSpec request specs) + React/TypeScript (Vitest, React Query, atomic-elements).

**Spec:** `docs/superpowers/specs/2026-12-17-about-endpoint-design.md`

## Global Constraints

- Gem version stays `2.5.0`. Gem work on branch `about-endpoint` (atomic_admin); Skipper work on a new branch `about-endpoint` off `main` (skipper).
- Default entries, in order: `"Atomic Admin"`, `"App"` (only when `app_version` is set), `"Rails"`, `"Ruby"`, `"Environment"`.
- Response shape: `{ "about": [{ "label": String, "value": String }, ...] }`.
- Skipper permission: `guard :show, :read` — any user with access to the backend.
- Old-backend copy, exactly: `This backend doesn't report version info yet.`
- Skipper UI: atomic-elements components and `$` style props first; verify props with the atomic-storybook MCP before using them.
- Skipper type check: the npx-cached tsc at `~/.npm/_npx/5abcb55351612887/node_modules/typescript/bin/tsc --noEmit -p .`; `main` has 5 errors, the branch must have no more.

## Review Focus

- **A host block that returns nil or a non-Hash** — expect a clear `ArgumentError` naming `AtomicAdmin.about`, not a 500 from `nil.map`.
- **Non-string values** (Integer, Symbol, `Pathname`) — sent as strings.
- **An `about` block that raises** — the endpoint returns 500 like any error; no special handling, but nothing is cached, so fixing config fixes the page.
- **A backend that 404s (pre-2.5)** — Skipper shows the old-backend copy, not the generic error.
- **A user without access to the backend** — 403 from Skipper, backend never called.

---

### Task 1: Gem — about configuration and list

**Files:**
- Modify: `lib/atomic_admin.rb`
- Test: `test/lib/about_test.rb`

**Interfaces:**
- Produces:
  - `AtomicAdmin.app_version` / `AtomicAdmin.app_version=` (`mattr_accessor`, default `nil`)
  - `AtomicAdmin.about_blocks` (`mattr_accessor`, default `[]`)
  - `AtomicAdmin.about(&block) -> nil` — appends the block
  - `AtomicAdmin.about_info -> Hash{String => String}` — defaults, then each block in order (each gets the previous hash, its return value replaces it), nil values dropped, values `to_s`
  - `AtomicAdmin.about_list -> Array<{label: String, value: String}>`

- [ ] **Step 1: Write the failing tests** in `test/lib/about_test.rb`. Save and restore `AtomicAdmin.app_version` and `AtomicAdmin.about_blocks` in `setup`/`teardown` (`about_blocks` as `.dup`).

```ruby
test "defaults list the gem, Rails, Ruby and environment" do
  assert_equal ["Atomic Admin", "Rails", "Ruby", "Environment"], AtomicAdmin.about_info.keys
  assert_equal AtomicAdmin::VERSION, AtomicAdmin.about_info["Atomic Admin"]
end

test "app_version adds App after the gem" do
  AtomicAdmin.app_version = "27.01.3"
  assert_equal ["Atomic Admin", "App", "Rails", "Ruby", "Environment"], AtomicAdmin.about_info.keys
end

test "about blocks run in order on the previous result" do
  AtomicAdmin.about { |info| info.merge("Commit" => "abc123") }
  AtomicAdmin.about { |info| info.except("Ruby").merge("Commit" => "#{info['Commit']}!") }
  assert_equal "abc123!", AtomicAdmin.about_info["Commit"]
  assert_not AtomicAdmin.about_info.key?("Ruby")
end

test "nil values are dropped and others become strings" do
  AtomicAdmin.about { |info| info.merge("Workers" => 3, "Region" => nil) }
  assert_equal "3", AtomicAdmin.about_info["Workers"]
  assert_not AtomicAdmin.about_info.key?("Region")
end

test "a block that doesn't return a Hash raises a clear error" do
  AtomicAdmin.about { |_info| nil }
  error = assert_raises(ArgumentError) { AtomicAdmin.about_info }
  assert_match "AtomicAdmin.about", error.message
end

test "about_list keeps the order as label/value pairs" do
  AtomicAdmin.app_version = "1.0"
  assert_equal({ label: "App", value: "1.0" }, AtomicAdmin.about_list[1])
end
```

- [ ] **Step 2: Run to verify they fail**

Run: `bin/rails test test/lib/about_test.rb`
Expected: errors, `NoMethodError` for `about_info` / `app_version=`.

- [ ] **Step 3: Implement** the interfaces above in `lib/atomic_admin.rb`. Keys are `String`s; Environment is `Rails.env.to_s`.

- [ ] **Step 4: Run to verify they pass**

Run: `bin/rails test test/lib/about_test.rb` then `bin/rails test`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/atomic_admin.rb test/lib/about_test.rb
git commit -m "feat: AtomicAdmin.app_version and about blocks"
```

### Task 2: Gem — about endpoint

**Files:**
- Create: `app/controllers/atomic_admin/v1/about_controller.rb`
- Modify: `config/routes.rb` (inside `namespace :v1`)
- Modify: `docs/overriding-controllers.md` or `README.md` (whichever documents `AtomicAdmin.configure`; add an "About" section)
- Test: `test/controllers/atomic_admin/about_controller_test.rb`

**Interfaces:**
- Consumes: `AtomicAdmin.about_list` (Task 1)
- Produces: `GET /api/admin/v1/about` (engine route; the dummy app mounts at `/atomic_admin`) → `{ about: AtomicAdmin.about_list }`, behind `validate_admin_token`

- [ ] **Step 1: Write the failing test** — an `ActionDispatch::IntegrationTest`:

```ruby
test "requires the admin token" do
  get "/atomic_admin/api/admin/v1/about"
  assert_response :unauthorized
end
```

Run: `bin/rails test test/controllers/atomic_admin/about_controller_test.rb`
Expected: FAIL, 404 (no route).

- [ ] **Step 2: Implement** `AtomicAdmin::V1::AboutController < AdminController` with `show` rendering `{ about: AtomicAdmin.about_list }`, and the route `get :about, to: "about#show"`.

- [ ] **Step 3: Run to verify it passes** — same command; Expected: PASS. Then `bin/rails test`, all pass. (The body is covered by Task 1's `about_list` tests; the gem has no JWT fixture to authenticate an integration request.)

- [ ] **Step 4: Document** `app_version` and `about` with the example from the spec, the defaults list, and "nil values are dropped".

- [ ] **Step 5: Commit**

```bash
git add app/controllers/atomic_admin/v1/about_controller.rb config/routes.rb test/controllers/atomic_admin/about_controller_test.rb <doc file>
git commit -m "feat: GET /api/admin/v1/about"
```

### Task 3: Skipper — about proxy

**Files:**
- Create: `app/controllers/api/v1/about_controller.rb`
- Modify: `config/routes.rb` (`get "about"` inside `resources :backends do ... end`, as `member`-less nested route → `/api/v1/backends/:backend_id/about`)
- Test: `spec/requests/api/v1/about_spec.rb`

**Interfaces:**
- Produces: `GET /api/v1/backends/:backend_slug/about` → the backend's JSON and status, unchanged.

- [ ] **Step 1: Write the failing specs**, modelled on `spec/requests/api/v1/role_capabilities_spec.rb` (same backend/user setup, `grant`, `sign_in`):

```ruby
it "proxies the backend's about list for users with access to the backend" do
  grant("remote:read:sites")
  body = { about: [{ label: "Atomic Admin", value: "2.5.0" }] }.to_json
  expect_any_instance_of(BackendApi).to receive(:get).with("about").
    and_return(instance_double(HTTParty::Response, body: body, code: 200))

  get "/api/v1/backends/#{backend.slug}/about"

  expect(response).to have_http_status(:ok)
  expect(JSON.parse(response.body)["about"].first["value"]).to eq("2.5.0")
end

it "passes a backend's 404 through" do
  grant("remote:read:sites")
  allow_any_instance_of(BackendApi).to receive(:get).with("about").
    and_return(instance_double(HTTParty::Response, body: { error: "Not Found" }.to_json, code: 404))

  get "/api/v1/backends/#{backend.slug}/about"

  expect(response).to have_http_status(:not_found)
end

it "refuses users without access to the backend" do
  expect_any_instance_of(BackendApi).not_to receive(:get)

  get "/api/v1/backends/#{backend.slug}/about"

  expect(response).to have_http_status(:forbidden)
end
```

- [ ] **Step 2: Run to verify they fail**

Run: `bundle exec rspec spec/requests/api/v1/about_spec.rb`
Expected: FAIL, routing error.

- [ ] **Step 3: Implement** `Api::V1::AboutController < Api::V1::BackendResourceController` with `namespace "about"`, `guard :show, :read`, and a `show` that does `res = backend.api.get(url)` and renders `parse(res.body)` with `status: res.code` (the inherited `show` appends an id). If `parse` raises on a non-JSON 404 body, rescue to `{}` keeping the status.

- [ ] **Step 4: Run to verify they pass** — same command, then `bundle exec rspec spec/requests`. Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add app/controllers/api/v1/about_controller.rb config/routes.rb spec/requests/api/v1/about_spec.rb
git commit -m "feat(backends): proxy the backend about endpoint"
```

### Task 4: Skipper — About tab

**Files:**
- Modify: `app/frontend/admin/libs/api/api.ts` (add `about()`), `app/frontend/admin/libs/api/schemas.ts` (add `AboutEntry`)
- Create: `app/frontend/admin/pages/About/About.tsx`, `app/frontend/admin/pages/About/index.tsx`
- Modify: `app/frontend/admin/router.tsx` (route `about` under `:backendSlug`), `app/frontend/admin/components/common/BackendResourcesNavigation.tsx` (link after Platforms)
- Test: `app/frontend/admin/pages/About/About.spec.tsx`

**Interfaces:**
- Consumes: Task 3's route.
- Produces:
  - `export interface AboutEntry { label: string; value: string }` in `schemas.ts`
  - `BackendApi#about(): Promise<{ about: AboutEntry[] }>` → `this.client.get(\`/backends/${this.backend}/about\`)`
  - `export function About()` page; query key via `useBackendQueryKey("about")`

- [ ] **Step 1: Write the failing specs** in `About.spec.tsx`, rendering `<About />` inside `QueryClientProvider` (`retry: false`), `ApiContext.Provider` with `{ about: vi.fn() } as unknown as BackendApi`, and `MemoryRouter` at `/socialize/about` with route `:backendSlug/about` (pattern: `RestoreInstanceButton.spec.tsx`).

```tsx
it("lists each label and value", async () => {
  renderAbout(vi.fn().mockResolvedValue({ about: [
    { label: "Atomic Admin", value: "2.5.0" },
    { label: "App", value: "27.01.3" },
  ] }));
  expect(await screen.findByText("Atomic Admin")).toBeTruthy();
  expect(screen.getByText("27.01.3")).toBeTruthy();
});

it("explains when the backend doesn't report version info", async () => {
  renderAbout(vi.fn().mockRejectedValue(new ApiError("Not Found", new Response(null, { status: 404 }))));
  expect(await screen.findByText("This backend doesn't report version info yet.")).toBeTruthy();
});

it("shows other errors as errors", async () => {
  renderAbout(vi.fn().mockRejectedValue(new ApiError("Boom", new Response(null, { status: 500 }))));
  expect(await screen.findByText(/Boom/)).toBeTruthy();
});
```

- [ ] **Step 2: Run to verify they fail**

Run: `npx vitest run app/frontend/admin/pages/About/About.spec.tsx`
Expected: FAIL, module not found.

- [ ] **Step 3: Implement** the interfaces. The page: a `Card` with the list as label/value rows (label in secondary text, value as text), atomic-elements components only — check `Card`, `Flex`/`Grid`, `Text` props in the storybook MCP first. Loading and non-404 errors follow how `Sites.tsx` / `LtiPlatforms.tsx` show them. Add the nav link and route.

- [ ] **Step 4: Run to verify they pass**

Run: `npx vitest run` then the tsc command from Global Constraints.
Expected: all specs pass; tsc reports the same 5 errors as `main`.

- [ ] **Step 5: Commit**

```bash
git add app/frontend/admin/libs/api app/frontend/admin/pages/About app/frontend/admin/router.tsx app/frontend/admin/components/common/BackendResourcesNavigation.tsx
git commit -m "feat(backends): About tab with the backend's versions"
```
