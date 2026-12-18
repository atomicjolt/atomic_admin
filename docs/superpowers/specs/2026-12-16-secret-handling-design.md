# Secret handling in atomic_admin

Covers skipper#57 (displaying and saving secrets) and skipper#151 (LTI secret read-only).

## Why

atomic_admin's controllers send secrets to the browser. `ApplicationInstancesController#json_for`
serializes every column on the instance plus the nested `application` and `site`, so
`canvas_token`, `canvas_content_migration_secret`, `proctorio_secret` and both `oauth_secret`s all
reach Skipper. `ApplicationsController` and `SitesController` send `oauth_secret` as well. Updates
use `permit!`, so clearing a secret field in the form saves a blank value over the stored secret.

## Goals

- Secrets never leave the host app. The client only sees a `<field>_preview`.
- When updating, a secret in the params replaces the stored value. A blank or missing secret keeps
  the stored value.
- Host apps can add their own secret fields with one line.
- Forms show secret fields in a consistent way, with a "Current secret: abcd...wxyz" message.
- `lti_secret` is still sent to the client but is read-only in every form (#151).

## Non-goals

- Clearing or regenerating a secret from the UI. That can be a separate action later if needed.
- Deriving the list of secret fields from encryption settings or form schemas.

## Approaches

- **A. Each controller declares its secrets (chosen).** A class-level `secret_attributes` list
  drives both the JSON filtering and the param handling. It's explicit, easy to find, and a host
  app adds a field in one line. Downside: a new secret field has to be added to the list.
- B. Treat `encrypted_attributes` as secret, with an allowlist. New encrypted fields are covered
  automatically, but the rule is implicit and depends on how each host app happens to encrypt
  things. An unencrypted `oauth_secret` would still leak.
- C. Mark secrets in the form schemas. Ruled out: the controller doesn't know which forms apply to
  a record, and the data API needs to be safe even for fields that aren't on any form.

## Design

### `AtomicAdmin::SecretAttributes` concern (included in `V1::AdminController`)

- `secret_attributes(*names)`: a class method that adds to an inherited `class_attribute`, so
  subclasses and host overrides extend the list without replacing it.
- `filter_secrets(json, names = self.class.secret_attributes)`: removes each name from the hash and
  sets `"<name>_preview" => AtomicAdmin::Schema.secret_preview(value)`.
- `without_blank_secrets(params_hash)`: removes secret keys whose values are blank.
- The base `json_for` / `json_for_collection` path applies `filter_secrets`. Controllers that
  build their own JSON call it themselves.

### Defaults

| Controller | Secrets |
|---|---|
| `ApplicationsController` | `oauth_secret` |
| `SitesController` | `oauth_secret` |
| `ApplicationInstancesController` | `canvas_token`, `canvas_content_migration_secret` |

The instance controller also filters the nested `application` and `site` hashes with their
controllers' lists (`oauth_secret`). Only the columns that actually appear in the JSON are
filtered, so a host app without a given column is unaffected.

`ApplicationsController#json_for`'s hand-rolled preview gets replaced by the concern.

### Schema helpers on `AtomicAdmin::Schema`

- `secret_preview(value)` returns `"#{value.first(4)}...#{value.last(4)}"`, or `"Not set"` when the
  value is blank. (Values under 16 characters just show `"****"`, so a preview never reveals more than
  half of a secret.)
- `secret_control(path, label:, value:, **props)` returns a `Control` for
  `#/properties/<path>` with `options.props.label`, `options.props.message =
  "Current secret: #{secret_preview(value)}"` and any extra props merged in, for example
  `read_only_when_inheriting` in learnosity.

### Schema changes in atomic_admin

- General Settings: `canvas_token` uses `secret_control`. `lti_secret` is `isReadOnly: true`.
- LTI 1.1 (XML config): `lti_secret` is `isReadOnly: true`.
- `AtomicApplicationUpdateSchema`: drop the unused `secret: { preview:, value: }` annotation and
  use `secret_control` for `oauth_secret`.

### Skipper

- Types: remove `canvas_token` and `oauth_secret` from the response types and add the
  `*_preview` fields. Update types can still send the secrets.
- Sites list: base the "Setup Required" warning on `oauth_secret_preview`.
- Sites form: show the current-secret message (the uischema is built in the frontend, so it
  gets built from the site being edited).

### Host apps (follow-up, learnosity)

- `secret_attributes :proctorio_secret`, then remove the manual `json.delete`.
- Proctoring schema uses `secret_control`.

## Left to the builder

- Tests in atomic_admin's dummy app covering: secrets absent from JSON, previews present,
  missing or blank secret keeps the stored value, a sent secret replaces it, and nested
  application/site filtering.
- A version bump and a note in `docs/overriding-controllers.md` about `secret_attributes`.
