# Secret Field Clearing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:**
- Secrets can be cleared from the admin UI. A missing field keeps the stored value, a string replaces it, and `null` clears it.
- Schemas mark secret fields with `writeOnly: true`.
- A Skipper `SecretControl` shows the preview from the record data and offers Clear and Undo.

**Architecture:**
- **atomic_admin:** `secret_params` lets `nil` through. A new `AtomicAdmin::Schema.secret_property` helper marks properties `writeOnly`. `secret_control` is removed, and the gem's form schemas go back to plain controls.
- **Skipper:** a new renderer, selected by `writeOnly`, wraps the package's unwrapped text control. It reads `<name>_preview` from the root form data.

**Tech Stack:** Rails engine (Minitest, `bin/rails test`), React + TypeScript + JSON Forms (Vitest, `npx vitest run`).

**Spec:** `docs/superpowers/specs/2026-12-17-secret-field-clear-design.md` (atomic_admin repo). It builds on `2026-12-16-secret-handling-design.md`.

## Global Constraints

- **Submitted data:** a missing field keeps the stored secret; `""` keeps it; a string replaces it; `null` clears it.
- **Previews:** always the first 4 and last 4 characters (`secret_preview`'s default). There is no `preview_length` option anywhere.
- **`lti_secret`:** unchanged. It is sent to the client and read-only. It is not a secret field.
- **Branches:** work on the existing `secret-handling` branches in both repos (PRs atomic_admin #91, skipper #281).
- **Copy:**
  - message: `Current secret: <preview>`, or `No secret set` when the preview is `"Not set"`;
  - placeholder: `Enter a new secret to replace it`, or `Enter a secret` when none is stored;
  - cleared state: `This secret will be removed when you save`;
  - buttons: `Clear`, `Undo`.

## Review Focus

1. **Typed, then cleared.** A user types a new value and then clicks Clear. Expected: the field becomes `null` and the typed value is discarded (test in Task 3).
2. **Older backends.** A backend sends a raw secret and no `<name>_preview`. Expected: the plain text input, as today, with no Clear (test in Task 3).
3. **Secrets nested deeper in the data.** A control's scope can point below the top level, for example `#/properties/config/properties/api_key`. Expected: the preview is read from the same parent object (`config.api_key_preview`) (test in Task 3).
4. **Nil reaching the model.** `null` must reach `update`. Learnosity's explicit `.permit(:canvas_token, ...)` keeps nil scalars. Expected: the model sets the column to nil (test in Task 1 at the params level).
5. **Required secret cleared.** Expected: the form shows a validation error and doesn't save. No code change is needed; `optionalNulls` already handles this. The final review checks it.

---

### Task 1: `secret_params` lets null through (atomic_admin)

**Files:**
- Modify: `app/controllers/concerns/atomic_admin/secret_attributes.rb` (`secret_params`)
- Modify: `docs/overriding-controllers.md` (the "Secret attributes" section)
- Test: `test/controllers/concerns/secret_attributes_test.rb`

**Interfaces:**
- Produces: `secret_params(params, names = ...)`, which drops `"#{name}_preview"` keys and secret keys whose value is exactly `""`. A `nil` value is kept.

- [ ] **Step 1: Replace the test "secret_params treats nil as blank" with:**

```ruby
test "secret_params keeps nil so the secret is cleared" do
  params = ActionController::Parameters.new(canvas_token: nil).permit!
  result = @controller.secret_params(params)
  assert result.key?("canvas_token")
  assert_nil result["canvas_token"]
end
```

The existing "drops blank secrets and preview keys" test (with `canvas_token: ""`) stays as it is.

- [ ] **Step 2: Run** `bin/rails test test/controllers/concerns/secret_attributes_test.rb`. Expected: 1 failure (`canvas_token` is missing).
- [ ] **Step 3: Implement.** Change the blank check in `secret_params` to `value == ""`. Update the module comment so it describes the three states.
- [ ] **Step 4: Run** the same command. Expected: 0 failures. Then run `bin/rails test` and confirm the whole suite passes.
- [ ] **Step 5: Update the docs.** Rewrite the update sentence in `docs/overriding-controllers.md`: a missing field or `""` keeps the secret, a string replaces it, `null` clears it.
- [ ] **Step 6: Commit:** `fix(controllers): null clears a secret; blank or missing keeps it`

---

### Task 2: `secret_property` replaces `secret_control` (atomic_admin)

**Files:**
- Modify: `lib/atomic_admin/schema/secrets.rb`
- Modify: `lib/atomic_admin/schema/application_instance_general_settings_schema.rb`
- Modify: `lib/atomic_admin/schema/atomic_application_update_schema.rb`
- Modify: `docs/overriding-controllers.md` (replace the `secret_control` example)
- Test: `test/lib/schema_secrets_test.rb`, `test/lib/secret_schemas_test.rb`

**Interfaces:**
- Produces: `AtomicAdmin::Schema.secret_property(type: ["string", "null"]) -> { type:, writeOnly: true }`.
- Removes: `AtomicAdmin::Schema.secret_control`. `secret_preview(value, length: 4)` stays.

- [ ] **Step 1: Write the failing tests.**
  - In `schema_secrets_test.rb`, delete the two `secret_control` tests and add:

```ruby
test "secret_property marks the property write-only" do
  assert_equal({ type: ["string", "null"], writeOnly: true }, AtomicAdmin::Schema.secret_property)
  assert_equal({ type: "string", writeOnly: true }, AtomicAdmin::Schema.secret_property(type: "string"))
end

test "secret_control is gone" do
  refute AtomicAdmin::Schema.respond_to?(:secret_control)
end
```

  - In `secret_schemas_test.rb`, replace the `canvas_token` and `oauth_secret` message assertions with these:

```ruby
# general settings
settings = AtomicAdmin::Schema::ApplicationInstanceGeneralSettingsSchema.new(application_instance: instance)
assert_equal true, settings.schema.dig(:properties, :canvas_token, :writeOnly)   # stub Site.all, see below
assert_nil find_control(settings.uischema, "#/properties/canvas_token").dig(:options, :props, :message)
assert_equal "Canvas Token", find_control(settings.uischema, "#/properties/canvas_token").dig(:options, :props, :label)
# application update
assert_equal true, schema.schema.dig(:properties, :oauth_secret, :writeOnly)
assert_nil find_control(schema.uischema, "#/properties/oauth_secret").dig(:options, :props, :message)
```

    General Settings' `schema` calls `Site.all`, and the dummy app has no `Site` model. Define a throwaway one for the test: `stub_const`-style, `Object.const_set(:Site, Class.new { def self.all = [] })` in `setup`, and remove it in `teardown`. Keep the `lti_secret` read-only assertions. Remove the JsonForm-interaction test's message assertion: it now checks that resolving doesn't raise and that the property has `writeOnly`.

- [ ] **Step 2: Run** `bin/rails test test/lib`. Expected: the new assertions fail.
- [ ] **Step 3: Implement.**
  - Add `secret_property`, delete `secret_control`, and update the comments in `secrets.rb`.
  - In both gem schemas:
    - the property becomes `AtomicAdmin::Schema.secret_property`;
    - the control becomes `{ type: "Control", scope: "#/properties/<name>", options: { props: { label: "<Label>" } } }`, with labels "Canvas Token" and "OAuth Secret".
  - `AtomicApplicationUpdateSchema` keeps `initialize(application:)` even though `uischema` no longer reads `application`.
- [ ] **Step 4: Run** `bin/rails test`. Expected: 0 failures.
- [ ] **Step 5: Update the docs.** Replace the `secret_control` example in `docs/overriding-controllers.md` with `secret_property` and a plain `Control`. Note that Skipper renders `writeOnly` string fields with a secret control that shows the preview and offers Clear.
- [ ] **Step 6: Commit:** `feat(schema): mark secrets writeOnly; replace secret_control with secret_property`. Then push.

---

### Task 3: `SecretControl` (Skipper)

**Files:**
- Create: `app/frontend/admin/forms/controls/SecretControl.tsx`
- Create: `app/frontend/admin/forms/controls/SecretControl.spec.tsx`
- Modify: `app/frontend/admin/forms/renderers.ts` (register it in `skipperRenderers`)

**Interfaces:**
- Produces:
  - `export function SecretControl(props: ControlProps)`;
  - `export const secretControlTester = rankWith(10, and(isStringControl, schemaMatches((s) => (s as any).writeOnly === true)))`;
  - `export function previewPath(path: string): string`, which turns the last dot-separated segment into `<segment>_preview`; `"config.api_key"` → `"config.api_key_preview"`.

**Behaviour:**
- Read the preview with `Resolve.data(useJsonForms().core?.data, previewPath(path))` from `@jsonforms/core`.
- **The preview is `undefined`:** render `<UnwrappedControls.AtomicTextControl {...props} />` unchanged.
- **`data === null`:** render the label, the text "This secret will be removed when you save", and an `Undo` button that calls `handleChange(path, undefined)`.
- **Otherwise:** render `AtomicTextControl` with `uischema` copied and given `options.props.message` and `options.props.placeholder` (see the copy in Global Constraints). Next to it, when the preview is not `"Not set"`, a `Clear` button calls `handleChange(path, null)`.
- **Components (atomic-elements only, props checked in storybook):**
  - the input and Clear sit in a `Flex $gap="2" $align="end"`, and Clear is `Button variant="secondary"`;
  - the cleared state is a `Label as="div"` (the field label) above a `Flex $align="center" $gap="2" $p="2" $bg="warning-clr-subtle" $color="warning-clr-subtle-text"` containing `MaterialIcon icon="warning"`, `Text`, and `Button variant="secondary"` (Undo);
  - border radius is the only thing that needs `SecretControl.module.css`.

- [ ] **Step 1: Write the failing spec.** Render through `<JsonForms>` with Skipper's `renderers`, `cells` and `ajv`, as `renderers.spec.tsx` does. The schema is `{ type: "object", properties: { canvas_token: { type: ["string","null"], writeOnly: true } } }`, with a single Control at `#/properties/canvas_token`. Capture data with `onChange={({ data }) => (latest = data)}`. Tests:
  - `shows the current preview` — data `{ canvas_token_preview: "abcd...wxyz" }` → the text `Current secret: abcd...wxyz` is present.
  - `says when no secret is set and hides Clear` — preview `"Not set"` → `No secret set` is shown, with no `Clear` button.
  - `Clear sets the value to null and shows the pending state` — click `Clear` → `latest.canvas_token === null`, and the text `This secret will be removed when you save` is shown.
  - `Undo removes the value` — after Clear, click `Undo` → `"canvas_token" in latest` is false, or the value is `undefined`.
  - `typed then cleared discards the typed value` — type `new-secret`, then click Clear → `latest.canvas_token === null`.
  - `falls back to the plain input without a preview` — data `{ canvas_token: "raw" }` → the input's value is `raw`, and there's no `Clear` button.
  - `previewPath handles nested paths` — `previewPath("config.api_key") === "config.api_key_preview"`, and `previewPath("canvas_token") === "canvas_token_preview"`.
  - `tester only picks writeOnly strings` — the result is > 0 with `writeOnly: true` and -1 (NOT_APPLICABLE) without it.
- [ ] **Step 2: Run** `npx vitest run app/frontend/admin/forms/controls/SecretControl.spec.tsx`. Expected: it fails because the module isn't found.
- [ ] **Step 3: Implement** `SecretControl.tsx` and register it in `renderers.ts`, the same way as `StatusSelectControl`.
- [ ] **Step 4: Run** the same command. Expected: all pass. Then run `npx vitest run`: the whole suite passes, and `renderers.spec.tsx` is still green.
- [ ] **Step 5: Commit:** `feat(forms): SecretControl for writeOnly fields with Clear/Undo`

---

### Task 4: Sites uses the secret control (Skipper)

**Files:**
- Modify: `app/frontend/admin/pages/Sites/schema.ts`
- Modify: `app/frontend/admin/pages/Sites/Sites.tsx`

**Changes:**
- `schema.ts`:
  - `oauth_secret` gets `writeOnly: true`;
  - remove `uischemaFor` and export a static `uischema` again (without the message);
  - keep `SECRET_NOT_SET` and `hasOauthSecret`.
- `Sites.tsx`: use `uischema` for both Create and Edit.

- [ ] **Step 1: Make the changes.**
- [ ] **Step 2: Verify.** Run `npx tsc --noEmit -p .` and confirm there are no new errors compared with main's 9. Then run `npx vitest run` and confirm everything passes.
- [ ] **Step 3: Commit:** `feat(sites): oauth_secret uses the secret control`. Then push.

---

## Out of scope

- Host apps (learnosity etc.) switching their own secret properties to `secret_property`.
- Revealing a stored secret.
