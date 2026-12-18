# Interaction Groups Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Host apps can put interactions in named groups, and Skipper's instance nav shows each group as a headed, always-open section.

**Architecture:** The gem tags each grouped interaction with `group: "<title>"` and keeps the `interactions` response a flat list, ordered so a group's members sit together at its first member's position. Skipper splits the list into runs and draws a heading above each group's run.

**Tech Stack:** Rails engine (Minitest, `bin/rails test`), React/TypeScript (Vitest, atomic-elements, CSS modules).

**Spec:** `docs/superpowers/specs/2026-12-17-interaction-groups-design.md`

## Global Constraints

- Gem version stays `2.5.0`. Gem work on branch `interaction-groups` (atomic_admin); Skipper work on a new branch `interaction-groups` off `main` (skipper).
- `resolve` output includes `group:` only when set; ungrouped output is unchanged.
- No nested groups: `group` inside a group raises `ArgumentError`.
- Skipper UI: atomic-elements components and `$` style props first; custom CSS only in `NavColumn.module.css`. Verify props with the atomic-storybook MCP.
- Skipper type check: the npx-cached tsc at `~/.npm/_npx/5abcb55351612887/node_modules/typescript/bin/tsc --noEmit -p .`; `main` has 5 errors, the branch must have no more.

## Review Focus

- **The same group opened twice, apart** — one section, at the first member's position.
- **Every interaction subclass** (`JsonForm`, `Launch`, `Resource`, `Readonly`, `Analytics`, `Capabilities`) still reports `group` from `resolve`.
- **Lookups by key and type** (`get`, `[]`, `for_type`, `each`) still find grouped interactions, so the engine's routes for `resource` / `capabilities` interactions are still drawn.
- **Skipper filters out interactions the user can't see** — a group whose members are all hidden draws no heading.
- **Narrow screens** — the nav becomes a scrolling row; headings are hidden there and the links stay in one row (ruling in this plan: a heading in a horizontal scroller reads as a link).

---

### Task 1: Gem — groups in the interaction manager

**Files:**
- Modify: `lib/atomic_admin/interaction/base.rb`, `lib/atomic_admin/interaction/manager.rb`
- Modify: the docs file that shows `application_instance_interactions` (README or `docs/`) — add a "Grouping interactions" example
- Test: `test/lib/interaction_groups_test.rb`

**Interfaces:**
- Produces:
  - `Interaction::Base#group` (`attr_accessor`, default `nil`); `initialize(..., group: nil, **kwargs)` so it stays out of `data`
  - `Base#resolve` adds `group: group` when `group` is present
  - `Manager#group(title) { |group| ... } -> nil`; the yielded object responds to `add(key, type:, **kwargs)` (delegates to the manager with `group: title`) and `group(*)` (raises `ArgumentError`, "Groups can't be nested")
  - `Manager#resolve` order: registration order, except members of a group move up to just after the group's first member

- [ ] **Step 1: Write the failing tests** in `test/lib/interaction_groups_test.rb`, on a fresh `AtomicAdmin::Interaction::Manager.new` (never the global managers):

```ruby
def keys_and_groups(manager)
  manager.resolve.map { |i| [i[:key], i[:group]] }
end

test "group tags its interactions and leaves others alone" do
  manager.add(:general, type: :analytics, controller: "X")
  manager.group("Access Control") do |group|
    group.add(:admins, type: :access_control, title: "App Admins")
  end
  assert_equal [[:general, nil], [:admins, "Access Control"]], keys_and_groups(manager)
  assert_not manager.resolve.first.key?(:group)
end

test "a group opened twice is one section at its first position" do
  manager.group("A") { |g| g.add(:a1, type: :access_control) }
  manager.add(:solo, type: :access_control)
  manager.group("A") { |g| g.add(:a2, type: :access_control) }
  assert_equal [:a1, :a2, :solo], manager.resolve.pluck(:key)
end

test "grouped interactions are still found by key and type" do
  manager.group("Tools") { |g| g.add(:things, type: :readonly, url: "/x") }
  assert_equal :things, manager[:things].key
  assert_equal [:things], manager.for_type(:readonly).map(&:key)
end

test "subclasses report their group" do
  manager.group("Forms") do |g|
    g.add(:form, type: :jsonform, schema: Class.new { def initialize(**) = nil; def schema = {}; def uischema = {} })
    g.add(:launch, type: :launch, launch: ->(**) { "https://x" }, aud: "x")
  end
  assert_equal ["Forms", "Forms"], manager.resolve(application_instance: nil).pluck(:group)
end

test "groups can't be nested" do
  assert_raises(ArgumentError) do
    manager.group("Outer") { |g| g.group("Inner") { nil } }
  end
end

test "group stays out of an interaction's data" do
  manager.group("G") { |g| g.add(:r, type: :readonly, url: "/x") }
  assert_not manager[:r].data.key?(:group)
end
```

(Adjust the `jsonform` / `launch` stand-ins to what their `resolve` actually calls — read `json_form.rb` and `launch.rb` first. Add `Resource`, `Readonly`, `Analytics` and `Capabilities` to the subclass test with the minimum kwargs each `initialize` requires.)

- [ ] **Step 2: Run to verify they fail**

Run: `bin/rails test test/lib/interaction_groups_test.rb`
Expected: errors, `NoMethodError` for `group`.

- [ ] **Step 3: Implement** the interfaces. For ordering, sort by `[position of the group's first member (or own order when ungrouped), order]`.

- [ ] **Step 4: Run to verify they pass** — same command, then `bin/rails test`. Expected: all pass.

- [ ] **Step 5: Document** grouping with the spec's initializer example.

- [ ] **Step 6: Commit**

```bash
git add lib/atomic_admin/interaction test/lib/interaction_groups_test.rb <doc file>
git commit -m "feat: group interactions"
```

### Task 2: Skipper — grouped instance nav

**Files:**
- Modify: `app/frontend/admin/types/interaction.ts` (`group?: string` on `BaseInteraction`)
- Create: `app/frontend/admin/pages/ApplicationInstanceSettings/navSections.ts`
- Modify: `app/frontend/admin/pages/ApplicationInstanceSettings/NavColumn.tsx`, `NavColumn.module.css`
- Test: `app/frontend/admin/pages/ApplicationInstanceSettings/navSections.spec.ts`, `NavColumn.spec.tsx`

**Interfaces:**
- Produces: `export function navSections<T extends { group?: string }>(interactions: T[]): { group?: string; interactions: T[] }[]` — consecutive interactions with the same `group` (or none) form one section; order kept.

- [ ] **Step 1: Write the failing tests**

`navSections.spec.ts`:

```ts
it("keeps ungrouped runs and groups consecutive members", () => {
  const sections = navSections([
    { key: "a" }, { key: "b", group: "G" }, { key: "c", group: "G" }, { key: "d" },
  ]);
  expect(sections.map((s) => [s.group, s.interactions.map((i) => i.key)])).toEqual([
    [undefined, ["a"]], ["G", ["b", "c"]], [undefined, ["d"]],
  ]);
});

it("returns nothing for no interactions", () => {
  expect(navSections([])).toEqual([]);
});
```

`NavColumn.spec.tsx` (render inside `MemoryRouter`):

```tsx
it("draws a labelled list for each group", () => {
  render(<MemoryRouter><NavColumn interactions={[
    { key: "general", title: "General Settings", icon: "settings", type: "jsonform" },
    { key: "admins", title: "App Admins", icon: "lock", type: "access_control", group: "Access Control" },
  ] as ApplicationInstanceInteraction[]} /></MemoryRouter>);

  const group = screen.getByRole("list", { name: "Access Control" });
  expect(within(group).getByRole("link", { name: "App Admins" })).toBeTruthy();
  expect(screen.getByRole("link", { name: "General Settings" })).toBeTruthy();
});

it("draws no heading without groups", () => {
  render(<MemoryRouter><NavColumn interactions={[
    { key: "general", title: "General Settings", icon: "settings", type: "jsonform" },
  ] as ApplicationInstanceInteraction[]} /></MemoryRouter>);
  expect(screen.queryAllByRole("list")).toHaveLength(1);
});
```

- [ ] **Step 2: Run to verify they fail**

Run: `npx vitest run app/frontend/admin/pages/ApplicationInstanceSettings`
Expected: FAIL, `navSections` not found / no list named "Access Control".

- [ ] **Step 3: Implement.** Add the type field and `navSections`. In `NavColumn`, map sections: ungrouped sections render their `<li>` links into the outer list as today; a group renders one outer `<li>` holding a heading (`Text` with `id`, small uppercase secondary — check `Text` props in the storybook MCP) and a nested `<ul className={styles.list} aria-labelledby={headingId}>` of its links. Heading spacing via style props. In the `width < 900px` block, hide the heading and let the nested list flow inline (`display: contents` on the group `<li>` and nested `<ul>`).

- [ ] **Step 4: Run to verify they pass**

Run: `npx vitest run` then the tsc command from Global Constraints.
Expected: all pass; tsc reports the same 5 errors as `main`.

- [ ] **Step 5: Commit**

```bash
git add app/frontend/admin/types/interaction.ts app/frontend/admin/pages/ApplicationInstanceSettings
git commit -m "feat(instances): group interactions in the settings nav"
```
