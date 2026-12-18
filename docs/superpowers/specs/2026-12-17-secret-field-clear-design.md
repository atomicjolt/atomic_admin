# Secret fields: clearing and a dedicated control

Follows `2026-12-16-secret-handling-design.md` (atomic_admin #91, skipper #281).

## Why

Secrets can't be cleared. The client never receives them, a blank value is dropped on the way
back, and so nothing a user does removes a stored secret. The preview is also written into the
form's uischema, so it goes stale after a save.

## Goals

- Three states in the submitted data:
  - **missing:** keep the stored secret;
  - **string:** replace it;
  - **`null`:** clear it.
- A Skipper control for secret fields: a text input showing the current preview, plus a Clear
  action with a clear pending state and Undo.
- The preview comes from the record data (`<name>_preview`), not the uischema.
- The schema marks a field as secret with the standard JSON Schema keyword `writeOnly: true`.

## Non-goals

- Revealing a stored secret.
- Confirmation dialogs. Nothing changes until Save, so Undo is enough.

## Approaches (decided)

- **A. `writeOnly: true` on the schema property (chosen).** This is the standard "sent in
  requests, never returned" keyword, and it describes the data rather than one form's layout.
- B. `options.format: "secret"` in the uischema. This matches how `status_select` works, but
  it repeats a fact about the data in every form that shows the field.

## Design

### atomic_admin

- **`secret_params`:** drops `*_preview` keys and `""` values. `nil` passes through, so the
  model clears the secret.
- **Preview length:** previews always show 4 characters from each end. There is no per-field
  `preview_length` option (dropped, together with `secret_control`).
- **Schema helpers:**
  - `AtomicAdmin::Schema.secret_property(type: ["string", "null"])` returns
    `{ type:, writeOnly: true }`.
  - `secret_control` is removed. It's unreleased and the uischema now uses a plain `Control`
    with a label.
  - `secret_preview(value, length:)` stays.
- **Gem schemas:** in General Settings (`canvas_token`) and Application Update
  (`oauth_secret`), the property uses `secret_property` and the control is a plain `Control`.
  `lti_secret` is unchanged: it's sent to the client and read-only.
- **Docs:** `docs/overriding-controllers.md` describes the three states and `writeOnly`.

### Skipper

- **`forms/controls/SecretControl.tsx`:**
  - The tester is a string control whose schema has `writeOnly: true`. It ranks above the
    package's renderers, like the other Skipper controls.
  - It reads `<name>_preview` from the form's root data (`useJsonForms().core.data`), as a
    sibling of the control's path.
  - **No preview key in the data** (a create form, or a backend on atomic_admin < 2.5): it
    renders the plain `UnwrappedControls.AtomicTextControl`, which is today's behaviour.
  - **Preview key present:** it renders `AtomicTextControl` with
    - `message`: "Current secret: abcd...wxyz", or "No secret set";
    - `placeholder`: "Enter a new secret to replace it";
    - a **Clear** button, shown only when a secret is stored. Clicking it calls
      `handleChange(path, null)`.
  - **Data is `null` (cleared):** in place of the input it shows "This secret will be removed
    when you save" with an **Undo** button that calls `handleChange(path, undefined)`.
  - It's registered in `forms/renderers.ts`.
- **Sites:** `schema.ts` marks `oauth_secret` with `writeOnly: true`, and `uischemaFor` goes back
  to a static `uischema` because the control now finds the preview itself.
  `hasOauthSecret` stays.
- **Validation:** secret properties must not be `required`. The client never has the stored
  value, so `required` would demand a retype on every save; with `["string", "null"]` it would also
  accept `null`. While a secret is pending removal, the control still shows the field's
  validation error. (Corrected after review: an earlier draft said `optionalNulls` covered a
  cleared required secret. It doesn't.)

## Left to the builder

- Layout and copy details of the Clear/Undo row, built from atomic-elements components and
  style props.
- Tests:
  - atomic_admin: the three states in `secret_params`, and preview length from the
    declaration.
  - Skipper: a small `SecretControl.spec.tsx` (renders the preview, Clear sets null, Undo
    removes the value, no-preview fallback). It's a new control with state, not a minor tweak.
