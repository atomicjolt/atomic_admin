# Secret Handling Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** atomic_admin never sends secrets to the client (it sends `<field>_preview` instead), keeps a stored secret when an update leaves it out or blank, and makes `lti_secret` read-only. Skipper is updated to match.

**Architecture:** An `AtomicAdmin::SecretAttributes` controller concern holds a class-level list of secret fields per controller. The concern filters them out of the JSON responses and cleans them out of update params. The `AtomicAdmin::Schema.secret_preview` / `secret_control` helpers render secret fields consistently in the server-built forms. Skipper's types and its own Sites form are updated to use the previews.

**Tech Stack:** Rails engine (atomic_admin, Minitest via `bin/rails test`), React + TypeScript (Skipper).

**Spec:** `docs/superpowers/specs/2026-12-16-secret-handling-design.md` (atomic_admin repo)

## Global Constraints

- Preview format: `"#{value.first(4)}...#{value.last(4)}"`. Blank → `"Not set"`. Length < 16 → `"****"`.
- Preview message copy: `"Current secret: #{preview}"`.
- Default secrets: Applications `oauth_secret`; Sites `oauth_secret`; ApplicationInstances `canvas_token`, `canvas_content_migration_secret`. Instance JSON also filters `oauth_secret` inside the nested `application` and `site` hashes.
- `lti_secret` is NOT a secret attribute. It is still sent to the client, and it is `isReadOnly: true` in General Settings and LTI 1.1.
- A blank or missing secret on update keeps the stored value. Clearing a secret is out of scope.
- Work on a branch named `secret-handling` in each repo (both repos are currently on `main`).
- Bump atomic_admin `VERSION` from `2.4.0` to `2.5.0`.

## Review Focus

1. **Preview keys sent back on update.** Skipper's edit forms send the record's data back, including `oauth_secret_preview` / `canvas_token_preview`. The controllers use `permit!`, so these would raise `UnknownAttributeError`. Expected: `*_preview` keys for declared secrets are dropped from update params (test in Task 2).
2. **Host app subclass adds a secret.** Learnosity subclasses `ApplicationInstancesController` and calls `super` in `json_for` and `update`. Expected: `secret_attributes :proctorio_secret` on the subclass extends the parent's list without changing it (test in Task 2), and the subclass's `super` applies the combined list (test in Task 3).
3. **Host app without a given column.** An app with no `canvas_content_migration_secret` column must not get a `canvas_content_migration_secret_preview` key added. Expected: only keys present in the hash are filtered (test in Task 2).
4. **Short or nil secrets.** `nil`, `""` and a 6-character value must not show the full value in the preview (test in Task 1).
5. **Nested site/application missing.** An instance with no site (`json["site"]` is nil) must not raise (test in Task 3).

---

### Task 1: Schema helpers

**Files:**
- Create: `lib/atomic_admin/schema/secrets.rb`
- Modify: `lib/atomic_admin/schema.rb` (require the new file before the other schema files)
- Test: `test/lib/schema_secrets_test.rb`

**Interfaces:**
- Produces:
  - `AtomicAdmin::Schema.secret_preview(value) -> String`
  - `AtomicAdmin::Schema.secret_control(path, label:, value:, **props) -> Hash`, returning
    `{ type: "Control", scope: "#/properties/#{path}", options: { props: { label:, message: "Current secret: #{secret_preview(value)}", **props } } }`

- [ ] **Step 1: Create the branch** – `git checkout -b secret-handling`

- [ ] **Step 2: Write the failing tests**

```ruby
require "test_helper"

class SchemaSecretsTest < ActiveSupport::TestCase
  test "secret_preview shows first and last four" do
    assert_equal "abcd...wxyz", AtomicAdmin::Schema.secret_preview("abcdefghijklmnopqrstuvwxyz")
  end

  test "secret_preview masks short values" do
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdef")
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdefgh")
  end

  test "secret_preview reports blank values as not set" do
    assert_equal "Not set", AtomicAdmin::Schema.secret_preview(nil)
    assert_equal "Not set", AtomicAdmin::Schema.secret_preview("")
  end

  test "secret_control builds a control with the preview message" do
    control = AtomicAdmin::Schema.secret_control(:proctorio_secret, label: "Proctorio Secret", value: "abcdefghijkl", isReadOnly: true)

    assert_equal "Control", control[:type]
    assert_equal "#/properties/proctorio_secret", control[:scope]
    assert_equal "Proctorio Secret", control.dig(:options, :props, :label)
    assert_equal "Current secret: abcd...ijkl", control.dig(:options, :props, :message)
    assert_equal true, control.dig(:options, :props, :isReadOnly)
  end
end
```

- [ ] **Step 3: Run and confirm failure** – `bin/rails test test/lib/schema_secrets_test.rb` → NoMethodError `secret_preview`

- [ ] **Step 4: Implement both methods** as `module_function`-style singleton methods on `AtomicAdmin::Schema` in `secrets.rb`.

- [ ] **Step 5: Run and confirm passing** – same command → 4 runs, 0 failures

- [ ] **Step 6: Commit** – `git commit -m "feat(schema): add secret_preview and secret_control helpers"`

---

### Task 2: SecretAttributes concern

**Files:**
- Create: `app/controllers/concerns/atomic_admin/secret_attributes.rb`
- Modify: `app/controllers/atomic_admin/v1/admin_controller.rb` (add `include AtomicAdmin::SecretAttributes`)
- Test: `test/controllers/concerns/secret_attributes_test.rb`

**Interfaces:**
- Consumes: `AtomicAdmin::Schema.secret_preview` (Task 1)
- Produces (all names are strings internally):
  - Class method `secret_attributes(*names)` adds to an inherited `class_attribute :secret_attribute_names` (default `[]`) by reassigning it (`self.secret_attribute_names += names.map(&:to_s)`), so the subclass list doesn't modify the parent's.
  - `filter_secrets(json, names = self.class.secret_attribute_names) -> Hash`. For each name that is a key in `json` (string or symbol key), it removes the key and sets `"#{name}_preview"` to `secret_preview(value)`. Returns `json`. If `json` is nil, it returns nil.
  - `secret_params(params, names = self.class.secret_attribute_names) -> ActionController::Parameters`. It returns params without `"#{name}_preview"` keys and without any secret whose value is blank.

- [ ] **Step 1: Write the failing tests** using a bare class: `Class.new { include AtomicAdmin::SecretAttributes; secret_attributes :canvas_token, :oauth_secret }` and a subclass of it.

```ruby
test "filter_secrets replaces secrets with previews" do
  json = { "canvas_token" => "abcdefghijkl", "nickname" => "x" }
  result = controller.filter_secrets(json)
  refute result.key?("canvas_token")
  assert_equal "abcd...ijkl", result["canvas_token_preview"]
  assert_equal "x", result["nickname"]
end

test "filter_secrets skips names that are not in the hash" do
  result = controller.filter_secrets({ "nickname" => "x" })
  refute result.key?("canvas_token_preview")
end

test "filter_secrets returns nil for nil" do
  assert_nil controller.filter_secrets(nil)
end

test "secret_params drops blank secrets and preview keys, keeps real values" do
  params = ActionController::Parameters.new(
    canvas_token: "", oauth_secret: "new-secret", canvas_token_preview: "abcd...ijkl", nickname: "x",
  ).permit!
  result = controller.secret_params(params)
  refute result.key?("canvas_token")
  refute result.key?("canvas_token_preview")
  assert_equal "new-secret", result["oauth_secret"]
  assert_equal "x", result["nickname"]
end

test "secret_params treats nil as blank" do
  params = ActionController::Parameters.new(canvas_token: nil).permit!
  refute controller.secret_params(params).key?("canvas_token")
end

test "subclasses extend without mutating the parent list" do
  sub = Class.new(klass) { secret_attributes :proctorio_secret }
  assert_equal %w[canvas_token oauth_secret proctorio_secret], sub.secret_attribute_names
  assert_equal %w[canvas_token oauth_secret], klass.secret_attribute_names
end
```

- [ ] **Step 2: Run and confirm failure** – `bin/rails test test/controllers/concerns/secret_attributes_test.rb` → NameError `AtomicAdmin::SecretAttributes`

- [ ] **Step 3: Implement the concern** (an `ActiveSupport::Concern` with a `class_methods` block). Include it in `AdminController`.

- [ ] **Step 4: Run and confirm passing** – same command → 6 runs, 0 failures. Then run `bin/rails test` and confirm the whole suite passes.

- [ ] **Step 5: Document** – add a "Secret attributes" section to `docs/overriding-controllers.md`. Show `secret_attributes :proctorio_secret` on a subclass and explain that `json_for`/`update` in the base controllers apply it.

- [ ] **Step 6: Commit** – `git commit -m "feat(controllers): add SecretAttributes concern"`

---

### Task 3: Apply to the controllers

**Files:**
- Modify: `app/controllers/atomic_admin/v1/applications_controller.rb`
- Modify: `app/controllers/atomic_admin/v1/sites_controller.rb`
- Modify: `app/controllers/atomic_admin/v1/application_instances_controller.rb`
- Test: `test/controllers/atomic_admin/secret_filtering_test.rb`

**Interfaces:**
- Consumes: `secret_attributes`, `filter_secrets`, `secret_params` (Task 2)

Changes:
- `ApplicationsController`: `secret_attributes :oauth_secret`. `json_for` becomes `filter_secrets(application.as_json.with_indifferent_access)` (this removes the old hand-built preview). `update` calls `@application.update!(secret_params(update_params))`.
- `SitesController`: `secret_attributes :oauth_secret`. `json_for` filters. `update` uses `secret_params(update_params)`.
- `ApplicationInstancesController`: `secret_attributes :canvas_token, :canvas_content_migration_secret`. At the end of `json_for`, apply `filter_secrets(json)`, then `filter_secrets(json["application"], ApplicationsController.secret_attribute_names)` and `filter_secrets(json["site"], SitesController.secret_attribute_names)`. `update` calls `instance.update(secret_params(update_params))`. Keep `update_params` itself unchanged, so learnosity's override still goes through `secret_params`.

The dummy app has no models, so the tests call `json_for` / `secret_params` on controller instances (`ApplicationsController.new`) with lightweight `Struct` records that define `as_json`. For the instance controller, stub `request_stats` (`controller.stub(:request_stats, {})`) and give the struct a `respond_to?` that returns false for the optional date/paid fields.

- [ ] **Step 1: Write the failing tests**

```ruby
test "applications json_for hides oauth_secret" do
  json = AtomicAdmin::V1::ApplicationsController.new.json_for(record("oauth_secret" => "abcdefghijkl", "name" => "a"))
  refute json.key?("oauth_secret")
  assert_equal "abcd...ijkl", json["oauth_secret_preview"]
end

test "sites json_for hides oauth_secret" do
  json = AtomicAdmin::V1::SitesController.new.send(:json_for, record("oauth_secret" => "abcdefghijkl"))
  refute json.key?("oauth_secret")
end

test "instance json_for hides its secrets and nested ones, keeps lti_secret" do
  json = instance_json(
    "canvas_token" => "abcdefghijkl", "lti_secret" => "lti-secret-value",
    "application" => { "oauth_secret" => "abcdefghijkl" }, "site" => { "oauth_secret" => "abcdefghijkl" },
  )
  refute json.key?("canvas_token")
  assert_equal "abcd...ijkl", json["canvas_token_preview"]
  assert_equal "lti-secret-value", json["lti_secret"]
  refute json["application"].key?("oauth_secret")
  refute json["site"].key?("oauth_secret")
end

test "instance json_for tolerates a missing site" do
  json = instance_json("canvas_token" => nil, "site" => nil)
  assert_nil json["site"]
  assert_equal "Not set", json["canvas_token_preview"]
end

test "host subclass secrets are filtered through super" do
  sub = Class.new(AtomicAdmin::V1::ApplicationInstancesController) { secret_attributes :proctorio_secret }
  json = instance_json({ "proctorio_secret" => "abcdefghijkl" }, controller_class: sub)
  refute json.key?("proctorio_secret")
  assert_equal "abcd...ijkl", json["proctorio_secret_preview"]
end
```

- [ ] **Step 2: Run and confirm failure** – `bin/rails test test/controllers/atomic_admin/secret_filtering_test.rb` → assertions fail because the secrets are present

- [ ] **Step 3: Make the controller changes listed above**

- [ ] **Step 4: Run and confirm passing** – same command → 5 runs, 0 failures. Then run `bin/rails test` and confirm the whole suite passes.

- [ ] **Step 5: Commit** – `git commit -m "fix(controllers): never send secrets to the client; keep stored secrets on blank update"`

---

### Task 4: Form schemas

**Files:**
- Modify: `lib/atomic_admin/schema/application_instance_general_settings_schema.rb`
- Modify: `lib/atomic_admin/schema/application_instance_xml_config_schema.rb`
- Modify: `lib/atomic_admin/schema/atomic_application_update_schema.rb`
- Modify: `lib/atomic_admin/version.rb` (`2.4.0` → `2.5.0`)
- Test: `test/lib/secret_schemas_test.rb`

**Interfaces:**
- Consumes: `AtomicAdmin::Schema.secret_control` (Task 1)

Changes:
- General Settings: replace the `canvas_token` control with `secret_control(:canvas_token, label: "Canvas Token", value: application_instance.canvas_token)`. Read the raw value, not `canvas_token_preview`, which host apps may not define. Add `options: { props: { isReadOnly: true } }` to the `lti_secret` control. `GeneralSettingsSchema#schema` calls `Site.all`; the test only calls `uischema`.
- XML config: add `isReadOnly: true` to the `lti_secret` props.
- Application update: remove the `secret:` key from `oauth_secret` in `schema`, and use `secret_control(:oauth_secret, label: "OAuth Secret", value: application.oauth_secret)` in `uischema`.

- [ ] **Step 1: Write the failing tests** with a helper `find_control(uischema, scope)` that walks `elements` recursively.

```ruby
test "general settings shows canvas_token as a secret and lti_secret read-only" do
  instance = Struct.new(:canvas_token).new("abcdefghijkl")
  ui = AtomicAdmin::Schema::ApplicationInstanceGeneralSettingsSchema.new(application_instance: instance).uischema
  assert_equal "Current secret: abcd...ijkl", find_control(ui, "#/properties/canvas_token").dig(:options, :props, :message)
  assert_equal true, find_control(ui, "#/properties/lti_secret").dig(:options, :props, :isReadOnly)
end

test "xml config shows lti_secret read-only" do
  ui = AtomicAdmin::Schema::ApplicationInstanceXmlConfigSchema.new(application_instance: Object.new).uischema
  assert_equal true, find_control(ui, "#/properties/lti_secret").dig(:options, :props, :isReadOnly)
end

test "application update shows oauth_secret preview and drops the old annotation" do
  schema = AtomicAdmin::Schema::AtomicApplicationUpdateSchema.new(Struct.new(:oauth_secret).new(nil))
  assert_nil schema.schema.dig(:properties, :oauth_secret, :secret)
  assert_equal "Current secret: Not set", find_control(schema.uischema, "#/properties/oauth_secret").dig(:options, :props, :message)
end
```

- [ ] **Step 2: Run and confirm failure** – `bin/rails test test/lib/secret_schemas_test.rb` → 3 failures

- [ ] **Step 3: Make the schema changes and bump the version**

- [ ] **Step 4: Run and confirm passing** – same command → 3 runs, 0 failures. Then run `bin/rails test` and confirm the whole suite passes.

- [ ] **Step 5: Commit** – `git commit -m "feat(schema): use secret_control for secrets; make lti_secret read-only; v2.5.0"`

---

### Task 5: Skipper

**Repo:** `/Users/seancollings/sourcecode/aj/skipper`, on branch `secret-handling`

**Files:**
- Modify: `app/frontend/admin/libs/api/schemas.ts`
- Modify: `app/frontend/admin/pages/Sites/schema.ts`
- Modify: `app/frontend/admin/pages/Sites/Sites.tsx`

Changes:
- `schemas.ts`: the response types (`Application`, `Site`, `ApplicationInstance`) drop `oauth_secret` / `canvas_token` and gain `oauth_secret_preview: string | null` / `canvas_token_preview: string | null`. The create/update types keep the secret fields as optional (`oauth_secret?: string | null`). Split the types where `Site = MetaFields<CreateSite>` currently derives the response type from the create type. `ApplicationInstance` already has `canvas_token_preview`.
- `Sites.tsx`: the warning condition becomes `!site.oauth_key || !site.oauth_secret_preview`.
- `Sites/schema.ts`: export `uischemaFor(site?: Site)`. It returns the current uischema, with the `oauth_secret` control's props gaining `message: \`Current secret: ${site?.oauth_secret_preview ?? "Not set"}\`` when a site is given. Create uses `uischemaFor()`, and Edit uses `uischemaFor(site)`. The server's preview is already formatted, so don't re-mask it.
- Per the project preference, no specs are needed for this UI tweak.

- [ ] **Step 1: Create the branch** – `git checkout -b secret-handling`

- [ ] **Step 2: Make the three file changes above**

- [ ] **Step 3: Type-check** – `npx tsc --noEmit -p .` → no new errors in the touched files. Fix every reference to a removed field that the compiler reports.

- [ ] **Step 4: Commit** – `git commit -m "feat(sites): use secret previews instead of raw secrets"`

---

## Out of scope (follow-up)

- Learnosity: add `secret_attributes :proctorio_secret`, remove the manual `json.delete("proctorio_secret")`, and switch the Proctoring schema to `secret_control`.
