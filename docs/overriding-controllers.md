# Overriding Controllers

The controllers that the gem provides are designed to be overridable.

To override the `ApplicationInstancesController` you create a new controller at the correct path, and can inherit from the gem's controller. For example:

```ruby
# app/controllers/atomic_admin/api/admin/v1/application_instances_controller.rb

class AtomicAdmin::Api::Admin::V1::ApplicationInstancesController < AtomicAdmin::V1::ApplicationInstancesController
  # Override the index action
  def index
      # Custom logic here
      super # Call the original method if needed
  end

  # Add any other custom actions or overrides here
end
```

Some controllers expose narrower seams that are preferable to overriding a whole
action. For deletes, override `destroy_instance` rather than `destroy` — see
[Deleting Application Instances](deleting-application-instances.md).


## Secret attributes

Secrets are never sent to the admin client. Each controller declares its secret
attributes. They are removed from `json_for` output and replaced with a
`<name>_preview` (for example `abcd...wxyz`, or `Not set`). On update, a blank
or missing secret keeps the stored value, a submitted string replaces it, and `null` clears it.

The gem's controllers come with these defaults:

| Controller | Secrets |
|---|---|
| `ApplicationsController` | `oauth_secret` |
| `SitesController` | `oauth_secret` |
| `ApplicationInstancesController` | `canvas_token`, `canvas_content_migration_secret`, plus `oauth_secret` in the nested `application` and `site` |

Add your app's own secrets in your override. They are added to the gem's list:

```ruby
class AtomicAdmin::Api::Admin::V1::ApplicationInstancesController < AtomicAdmin::V1::ApplicationInstancesController
  secret_attributes :proctorio_secret
end
```

This applies as long as your overrides call `super` from `json_for` and
`update`. Any controller built on `AtomicAdmin::V1::AdminController` gets this
too: its default `json_for` filters the declared secrets. If you build the JSON
yourself, call `filter_secrets(json, record)` (the preview is read from the record, so it works even if your model's `as_json` already hides the secret); on update, pass your params through
`secret_params(update_params)`. Use `AtomicAdmin::Schema.secret_control` to render the field in a
form schema:

```ruby
AtomicAdmin::Schema.secret_control(:proctorio_secret, label: "Proctorio Secret", value: application_instance.proctorio_secret)
```
