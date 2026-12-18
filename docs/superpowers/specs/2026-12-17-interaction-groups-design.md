# Interaction groups — design

## Intent

Let a host app group related interactions (e.g. "Access Control": App Admins, Role Capabilities)
so the instance nav in Skipper is easier to scan. Interactions don't have to be in a group.

**Non-goals:** collapsible groups, nested groups, group icons, grouping in Skipper's
application-level actions menu.

## Approaches

1. **A `group` field on each interaction (chosen).** The `interactions` response stays a flat
   list; grouped entries carry `group: "Access Control"`. Older Skippers ignore the field and
   keep the flat nav. The gem's lookups by key and type (`get`, `[]`, `for_type`, used to draw
   routes) don't change.
2. Nested groups in the response. Rejected: older Skippers would show a group as an unknown
   interaction, and every lookup by key or type would have to walk a tree.
3. A separate `groups` list beside `interactions`. Rejected: compatible, but has to be kept in
   step with the interactions, for nothing over approach 1.

## Gem (atomic_admin, stays 2.5.0)

```ruby
config.application_instance_interactions.tap do |inter|
  inter.add(:general_settings, ...)
  inter.group("Access Control") do |group|
    group.add(:access_control, type: :access_control, title: "App Admins", icon: "lock")
    group.add(:role_capabilities, type: :capabilities, ...)
  end
  inter.add(:xml_config, ...)
end
```

- `Manager#group(title, &block)` yields an object whose `add(key, type:, **kwargs)` calls the
  manager's `add` with `group: title`. Works on both managers (application and application
  instance).
- `Interaction::Base` gains a `group` attribute (default `nil`), taken out of the keyword args so
  it doesn't land in `data`. `resolve` includes `group:` only when it's set, so ungrouped output
  is unchanged. Subclasses that override `resolve` must keep it: check `JsonForm`, `Launch`,
  `Resource`, `Readonly`, `Analytics`, `Capabilities`.
- Order: `Manager#resolve` keeps registration order, except that a group's interactions are
  pulled together at the position of the group's first interaction (so `group("X")` called twice,
  apart, still gives one section). Within a group, registration order.
- Groups inside a group are not supported; calling `group` on the yielded object raises
  `ArgumentError`.
- Docs: a short section showing `group` in the README or the overriding docs.

## Skipper

- Type: `group?: string` on the base interaction type in `types/interaction.ts`.
- `NavColumn` draws runs of interactions: ungrouped ones as today, and each group as a heading
  (small, uppercase, secondary text, atomic-elements `Text`) followed by its links, always open.
  The list markup stays accessible: each group's links sit in their own list labelled by the
  heading.
- The settings home page and the application actions menu ignore `group`.

## Left to the builder

- How `NavColumn` splits the list into runs (a small helper with its own spec is expected).
- Heading spacing, via style props first.
