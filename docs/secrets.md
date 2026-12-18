# Secrets

Secrets such as OAuth secrets, Canvas tokens and API keys are never sent to the
admin client. The client shows a preview of each one, and can replace or clear
it.

## How it works

Each controller declares its secret attributes. They are removed from
`json_for` output and replaced with a `<name>_preview` (for example
`abcd...wxyz`, or `Not set`). On update:

| Submitted value | Result |
|---|---|
| missing or `""` | the stored secret is kept |
| a string | the stored secret is replaced |
| `null` | the stored secret is cleared |

The gem's controllers come with these defaults:

| Controller | Secrets |
|---|---|
| `ApplicationsController` | `oauth_secret` |
| `SitesController` | `oauth_secret` |
| `ApplicationInstancesController` | `canvas_token`, `canvas_content_migration_secret`, plus `oauth_secret` in the nested `application` and `site` |

## Declaring your app's secrets

Add them in your controller override (see
[Overriding Controllers](overriding-controllers.md)). They are added to the
gem's list:

```ruby
class AtomicAdmin::Api::Admin::V1::ApplicationInstancesController < AtomicAdmin::V1::ApplicationInstancesController
  secret_attributes :proctorio_secret
end
```

This applies as long as your overrides call `super` from `json_for` and
`update`. Any controller built on `AtomicAdmin::V1::AdminController` gets this
too: its default `json_for` filters the declared secrets.

If you build the JSON yourself, call `filter_secrets(json, record)`. The
preview is read from the record, so it works even if your model's `as_json`
already hides the secret. On update, pass your params through
`secret_params(update_params)`.

## Marking a field as a secret in a form

Use `AtomicAdmin::Schema.secret_property` in the schema, which returns
`{ type: ["string", "null"], writeOnly: true }`, and a plain `Control` in the
uischema:

```ruby
properties: {
  proctorio_secret: AtomicAdmin::Schema.secret_property,
}

{ type: "Control", scope: "#/properties/proctorio_secret", options: { props: { label: "Proctorio Secret" } } }
```

Don't list a secret property in `required`. The client never has the stored
value, so a required secret would have to be retyped on every save.

## What the admin client shows

Skipper renders `writeOnly` string fields with a secret control:

- It shows the record's `<name>_preview`.
- Typing a value replaces the secret on save.
- **Clear** sends `null` to remove the secret, and **Undo** takes that back before saving.
- Leaving the field alone keeps the stored secret.

## Previews

`AtomicAdmin::Schema.secret_preview(value, length: 4)` builds a preview: the
first and last `length` characters, `****` for values shorter than
`length * 4` (so a preview never shows more than half of a secret), and
`Not set` for blank values.

## LTI 1.1 secrets

`lti_secret` is not a secret attribute. Admins need it to set up an LTI 1.1
install in the LMS, so the General Settings and LTI 1.1 forms send it and show
it read-only.
