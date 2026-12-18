# Interactions

Interactions are the pages an app adds to the admin app. Register them in an
initializer: `config.application_instance_interactions` for an app instance's
settings nav, and `config.application_interactions` for an application's
actions.

```ruby
AtomicAdmin.configure do |config|
  config.application_instance_interactions.tap do |inter|
    inter.add(:general_settings, type: :jsonform, title: "General Settings", icon: "settings", schema: ...)
  end
end
```

Every interaction takes a key (used in the URL), `type:`, `title:` and `icon:` (a
[Material Icons](https://fonts.google.com/icons) name), plus optional
`permissions:` and `group:` (see below). Interactions are shown in the order
they're added.

| Type | What the admin app shows | Extra options |
|---|---|---|
| [`analytics`](#analytics) | A usage dashboard | `controller:` |
| [`jsonform`](#jsonform) | A form built from a JSON schema | `schema:` |
| [`launch`](#launch) | One of your app's own pages, launched in a frame | `launch:`, `aud:` |
| [`readonly`](#readonly) | HTML your app renders | `url:` |
| [`access_control`](#access_control) | Which of the instance's users are app admins | none |
| [`lti_advantage`](#lti_advantage) | Pinned client IDs, deployments and platform GUIDs | `restricted_client_id_prefixes:`, `restricted_client_id_issuers:` |
| [`capabilities`](#capabilities) | Which roles get which capabilities | `provider:` |
| [`resource`](#resource) | Not shown by Skipper yet | `controller:`, `table:`, `plural:`, `singular:`, `actions:` |

Application interactions (`config.application_interactions`) can be `jsonform` or `launch`.

## Permissions

Any interaction type can restrict who sees it by passing `permissions:` — an array of permission strings. A user only sees the interaction if they hold at least one of the listed permissions. An empty or omitted `permissions:` array (the default) means the interaction is visible to everyone who can already access the backend.

```ruby
inter.add(
  :activity_manager,
  type: :launch,
  title: "Activity Manager",
  icon: "launch",
  launch: lambda { |**_| "https://assessments.atomicjolt.xyz/admin/launches/init" },
  aud: config.audience,
  permissions: ["remote:launch:activity_manager"],
)
```

Adding a new permission string here requires creating a matching `Permission` row in skipper and assigning it to the relevant `Role`(s) — otherwise the interaction will be invisible to everyone until that's done.

## Groups

Put related interactions under a heading in the admin app's settings nav with `group`. Interactions don't have to be in a group.

```ruby
config.application_instance_interactions.tap do |inter|
  inter.add(:general_settings, type: :jsonform, title: "General Settings", icon: "settings", schema: ...)

  inter.group("Access Control") do |group|
    group.add(:access_control, type: :access_control, title: "App Admins", icon: "lock")
    group.add(:role_capabilities, type: :capabilities, title: "Role Capabilities", icon: "admin_panel_settings", provider: ...)
  end
end
```

- Each grouped interaction is sent with `group: "Access Control"`; ungrouped ones are sent as before. Admin apps that don't know about groups show a flat list.
- A group shows where its first interaction was added. Calling `group` again with the same title adds to that group.
- Groups can't be nested.

## `analytics`

Display a usage dashboard for the instance. `controller:` names your controller
for `GET .../application_instances/:application_instance_id/stats`, which the
dashboard reads.

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :analytics,
      type: :analytics,
      title: "Analytics",
      icon: "bar_chart",
      controller: "Admin::AccountAnalyticsController",
    )
end
```

## `jsonform`

Display a custom JSON form using [JSONForms](https://jsonforms.io/).

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :general_settings,
      type: :jsonform,
      title: "General Settings",
      icon: "settings",
      schema: AtomicAdmin::Schema::ApplicationInstanceGeneralSettingsSchema,
    )
end
```

### Pre-defined Schemas

AtomicAdmin provides several pre-defined schemas that can be used with the `jsonform` interaction:

- **ApplicationInstanceGeneralSettingsSchema**: General settings for an application instance, including nickname, primary contact, LMS URL, domain settings, and LTI configurations.

- **ApplicationInstanceLicenseDetailsSchema**: Manage license details including paid status, license dates, number of licensed users, and license type (monthly, yearly, or FTE).

- **ApplicationInstanceTrialDetailsSchema**: Configure trial details including start/end dates, number of trial users, and trial notes.

- **ApplicationInstanceXmlConfigSchema**: Manage LTI 1.1 configurations, including key, secret, and XML configuration.

- **ApplicationInstanceConfigurationSchema**: Edit custom application instance configuration and LTI configuration as JSON.

- **AtomicApplicationUpdateSchema**: Update application settings including description, OAuth key, and OAuth secret.

- **ApplicationInstanceCreateSchema**: Create a new application instance with basic settings like nickname, primary contact, LTI key, and site.

### Creating Custom Schemas

You can create your own schema by defining two methods: `schema` and `uischema`. The `schema` method defines the JSON schema, while the `uischema` method defines the UI schema.

```ruby
class YourCustomSchema
    def schema
        # Define your JSON Schema here
        {
            type: "object",
            properties: {
                field_one: {
                    type: "string",
                    minLength: 1,
                },
                field_two: {
                    type: ["string", "null"],
                },
                # Add more fields as needed
            },
            required: ["field_one"],
        }
    end

    def uischema
        # Define your UI Schema here (layout)
        {
            type: "VerticalLayout",
            elements: [
                {
                    type: "Control",
                    scope: "#/properties/field_one",
                    options: {
                        # Optional formatting options
                        format: "textarea",
                    },
                },
                {
                    type: "Control",
                    scope: "#/properties/field_two",
                },
            ]
        }
    end
end
```

For more complex schemas, you can:

- Use nested layouts with `Group`, `VerticalLayout`, and `HorizontalLayout`
- Add custom formatting with the `options` property
- Define field validation with JSON schema properties like `minLength`, `pattern`, etc.
- Use `oneOf` with mapped values for dropdowns and radio buttons

## `launch`

Open one of your app's own pages inside the admin app. When the page opens, the
admin app posts a form to the URL `launch:` returns, with an `authorization`
field holding a JWT it signed. The token has `aud:` as its audience,
`purpose: "admin_panel_launch"`, and the `application_id` and
`application_instance_id` it was opened for. Verify it against the admin app's
JWKS before trusting it.

`launch:` gets the same keyword arguments as a schema (such as
`application_instance:`) and returns the URL. The page can resize its frame by
posting Canvas's `lti.frameResize` message.

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :customer_access,
      type: :launch,
      title: "Customer Access",
      icon: "launch",
      launch: lambda { |**_| "https://app.example.com/admin/launches/init" },
      aud: config.audience,
    )
end
```

## `readonly`

Show HTML your app renders. `url:` gets the same keyword arguments as a schema
and returns a path on your admin API. The admin app requests it and shows the
`html` from the `{ "html": "..." }` it returns.

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :usage_summary,
      type: :readonly,
      title: "Usage Summary",
      icon: "summarize",
      url: lambda { |application_instance:, **_| "/usage_summaries/#{application_instance.id}" },
    )
end
```

## `access_control`

Lists the instance's users and lets admins make them app admins, or remove
them. It uses the gem's users endpoints, so it needs no options.

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :access_control,
      type: :access_control,
      title: "App Admins",
      icon: "manage_accounts",
    )
end
```

## `lti_advantage`

Displays a page for managing pinned Client IDs, Deployments, and Platform Instance GUIDs.

To stop some client IDs from being pinned, pass `restricted_client_id_prefixes:`
(`[{ iss:, prefix:, reason: }]`: refuse client IDs from `iss` that start with
`prefix`, showing `reason`) or `restricted_client_id_issuers:` (issuers whose
client IDs can't be pinned at all; pin by deployment instead).

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :lti_advantage,
      type: :lti_advantage,
      title: "LTI Advantage",
      icon: "extension",
      restricted_client_id_prefixes: [
        { iss: "https://canvas.instructure.com", prefix: "170000", reason: "Pin by deployment instead." },
      ],
      restricted_client_id_issuers: ["https://blackboard.com"],
    )
end
```

## `capabilities`

Lets Skipper edit which roles get which capabilities (role capabilities). Skipper renders a matrix of capabilities by roles; each cell shows what the role grants by default or an override row (`ALLOW`, `DENY` or `PROHIBIT`) at one scope: everywhere, one account or one course.

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :role_capabilities,
      type: :capabilities,
      title: "Role Capabilities",
      icon: "admin_panel_settings",
      provider: "MyApp::RoleCapabilitiesProvider",
    )
end
```

Registering the interaction adds these routes under each application instance:

- `GET  .../application_instances/:application_instance_id/role_capabilities`: the catalog, roles, override rows and the scopes they use
- `PATCH .../application_instances/:application_instance_id/role_capabilities`: replace one role's rows at one scope, `{ role: { name: }, scope: "global" | "account:<id>" | "course:<context id>", overrides: { capability => mode } }`
- `GET  .../application_instances/:application_instance_id/role_capabilities/scopes?q=`: search accounts and courses

Skipper reads them with `remote:read:applications` and saves with `remote:write:applications`.

The gem's controller reads and writes rows through the host's `RoleCapability` model (`role`, `capability`, `mode`, `context_id`, `account_id`) and `Role` model (`name`), in the application instance's tenant. Everything else comes from the provider: a subclass of `AtomicAdmin::RoleCapabilities::Provider`, named as a string so it reloads in development. The controller builds one per request with `application_instance:`, so the catalog can differ between instances.

```ruby
# app/lib/my_app/role_capabilities_provider.rb
class MyApp::RoleCapabilitiesProvider < AtomicAdmin::RoleCapabilities::Provider
  # Required: [{ name:, group:, label:, description: }] in display order
  def capability_catalog
    Capabilities.catalog
  end

  # Required: the capability names a role grants with no override rows
  def role_defaults(role)
    Capabilities.default_capabilities_for_role(role.name)
  end
end
```

Optional hooks (see `AtomicAdmin::RoleCapabilities::Provider` for their defaults):

- `capability_groups`: `[{ key:, label: }]` naming the catalog's groups, in order
- `role_tiers`, `role_tier(role)`: the default sets roles fall into (`[{ key:, label: }]`, highest first) and each role's tier; columns are ordered by tier
- `listed_roles`: the roles that get a column (every role by default)
- `role_display_name(role)`, `role_kind(role)`: how a role that is not a standard LTI role URI is titled and described
- `custom_roles`, `custom_role?(role)`, `role_for_update(name)`: let roles that have not launched yet be added by name, e.g. `{ label: "Canvas custom role", prefix: "canvas:", example: "Grade Viewer" }`; by default an update must name an existing role
- `account_scopes(ids)`, `course_scopes(context_ids)`, `search_scopes(term)`, `valid_account_id?(id)`: name and find accounts and courses, built with `account_scope_json` and `course_scope_json`. Course scopes cannot be saved until `course_scopes` returns the courses that exist
- `notes`: short notes shown under the matrix, such as how a role's defaults depend on the user's other roles
- `replace_overrides!(role, overrides, context_id:, account_id:)`: how one role's rows at one scope are replaced

## `resource`

Defines a list of your app's own records under an instance. The gem adds
`resources <key pluralized>` routes under each application instance, served by
`controller:`. Skipper doesn't show this interaction yet, and nothing uses it.

The interaction sends `plural`, `singular` and `table` to the admin app as
given. Each of `actions:` is `{ type:, label:, schema: }`; `schema` is optional,
and when given its `schema` and `uischema` are sent with the action.

```ruby
config.application_instance_interactions.tap do |inter|
    inter.add(
      :rubric,
      type: :resource,
      title: "Rubrics",
      icon: "list",
      controller: "Admin::RubricsController",
      plural: "Rubrics",
      singular: "Rubric",
      table: {}, # sent to the admin app as is
      actions: [{ type: "update", label: "Edit", schema: Admin::Schemas::RubricSchema }],
    )
end
```
