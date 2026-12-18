# Job queue — design

## Intent

Support and developers need to see a backend's failing background jobs and retry them, from
Skipper, without opening each app's que-web. Everything que-web shows today should be available.

Every app using atomic_admin runs Que 2.x (registrar-2 on 2.2.1, the rest on 2.4.1) and mounts
que-web, but we don't want Skipper or the gem's API tied to Que: a later app on Solid Queue or
GoodJob should only need a new adapter.

**Goals**

- Per backend: counts by state, paged lists of jobs per state with search by job class, a job's
  full detail, retry and delete for one job, retry all and delete all for a state.
- A small adapter interface in the gem; a Que 2 adapter shipped with it.
- Read and write split by permission in Skipper.

**Non-goals**

- A cross-backend overview ("which backends have failures right now").
- Job history, metrics, charts, enqueueing jobs, editing args.
- Adapters other than Que (the interface just has to allow them).
- Rolling it out to the backend apps (bumping them to 2.6, setting `config.job_adapter`,
  removing que-web). This work stops at the gem release plus Skipper; until an app adopts it,
  Skipper shows "doesn't report jobs yet" for that backend.

**Anti-goals**

- The gem requiring Que, or Skipper/API shapes that leak Que concepts (advisory locks, `que_jobs`
  columns) beyond what a generic job has.
- Retry/delete touching a job that is currently running.

## Approaches

1. **A jobs API in the gem with a pluggable adapter (chosen).** Controllers talk only to
   `AtomicAdmin.job_adapter`; Skipper proxies like About and renders its own pages. More to build
   (we rebuild que-web's screens), but it matches Skipper's UI and permissions and isn't Que-bound.
2. Proxy que-web through Skipper. Fastest, but it's Sinatra HTML through a JSON proxy, has its
   own auth, doesn't look like Skipper, and locks us into Que. Rejected.
3. Skipper reads backend databases directly. Skipper has no such access and shouldn't. Dropped.

## Job states

Each job is in exactly one state, checked in this order:

| State      | Que 2 meaning                                                          |
|------------|------------------------------------------------------------------------|
| `running`  | holds a Que advisory lock (being worked right now)                     |
| `finished` | `finished_at` set (job called `finish`; kept in the table)             |
| `expired`  | `expired_at` set (ran out of retries; only runs again if retried)      |
| `failing`  | `error_count > 0` (will retry on its own at `run_at`)                  |
| `scheduled`| everything else (`error_count = 0`, waiting for `run_at`)              |

Differences from que-web, my calls: que-web lumps expired into Failing and finished into
Scheduled; we split both out. "Failing" in Skipper's UI means `failing`; `expired` gets its own
count and list, since those need a human.

`scheduled` includes jobs whose `run_at` has passed but no worker has picked up yet; the job JSON
carries `run_at` so the UI flags past-due ones (as que-web does).

## Gem (atomic_admin)

### Configuration

```ruby
AtomicAdmin.configure do |config|
  config.job_adapter = AtomicAdmin::Jobs::QueAdapter.new
end
```

- `mattr_accessor :job_adapter, default: nil`.
- The jobs routes are always drawn; with no adapter the controller answers 404 (`No job adapter
  configured`), so Skipper shows "not supported". (Changed from "routes not drawn" while planning:
  it's testable and doesn't depend on initializer order.)
- `AtomicAdmin::Jobs::QueAdapter` lives in `lib/atomic_admin/jobs/que_adapter.rb` and is **not**
  required by `lib/atomic_admin.rb`; it's autoloaded/required on reference and references `Que`
  only inside methods. The gemspec does not add `que`.
- `QueAdapter.new(table: "public.que_jobs")` names the jobs table when it isn't on the request's
  search_path: the template apps switch Apartment tenant schemas per request, while `que_jobs`
  lives in `public`. Default `"que_jobs"`; quoted as `"table"` or `"schema.table"`. (Added while
  testing in Atomic Assessments; the gem stays unaware of the tenant strategy.)

### Adapter interface

`AtomicAdmin::Jobs::Adapter` documents the contract (a base class raising `NotImplementedError`).
All return plain hashes/arrays, ready to render.

| Method                                   | Returns                                                         |
|------------------------------------------|-----------------------------------------------------------------|
| `states`                                 | the states this adapter supports, in display order, e.g. `%w[running scheduled failing expired finished]` |
| `stats(search: nil)`                     | `{ "running" => 1, "scheduled" => 40, ... }` for every state    |
| `jobs(state:, search: nil, page: 1, per_page: 25)` | `{ jobs: [job, ...], total: Integer }`                |
| `job(id)`                                | a job with detail, or `nil`                                     |
| `retry_job(id)`                          | `true`, or `false` if the job is running or gone                |
| `delete_job(id)`                         | `true`, or `false` if the job is running or gone                |
| `retry_all(state:)`                      | number of jobs retried                                          |
| `delete_all(state:)`                     | number of jobs deleted                                          |

A **job** hash (list and detail):

```json
{
  "id": "123",
  "job_class": "SyncRosterJob",
  "queue": "default",
  "priority": 100,
  "state": "failing",
  "run_at": "2026-12-18T17:00:00Z",
  "error_count": 3,
  "last_error_message": "Net::ReadTimeout",
  "args": [...],
  "kwargs": {...}
}
```

Detail adds `"last_error_backtrace": "..."` and `"expired_at"`, `"finished_at"` when set. `id` is a
string so other adapters (UUID ids) fit. `job_class` is the ActiveJob class when the Que job is an
ActiveJob wrapper (`ActiveJob::QueueAdapters::QueAdapter::JobWrapper`), otherwise Que's
`job_class`; `args` for a wrapped job are the ActiveJob `arguments`.

Search matches job class, case-insensitive substring, including the wrapped ActiveJob class (as
que-web does).

### Que adapter

- Raw SQL via `Que.execute` (decided while planning: it runs on whatever connection the host gave
  Que, so it's testable against a separate Postgres database), with the running check from que-web: join `pg_locks` advisory locks on
  `(classid::bigint << 32) + objid::bigint = que_jobs.id`.
- `running` list: jobs that hold a lock (que-web uses `Que.job_states`; either is fine as long as
  it returns the job hash above).
- Retry: in one statement, take `pg_try_advisory_lock(id)`; if locked, set `run_at = now()`,
  `expired_at = NULL`, then unlock. Returns false if the lock wasn't taken. Retry leaves
  `error_count` alone (que-web does too).
- Retry only applies to `scheduled`, `failing` and `expired` jobs (my call). The update matches
  `finished_at IS NULL`, so a finished job returns false (409) instead of reporting success and
  never running; a running job fails the lock. Skipper doesn't show Retry for `running` or
  `finished` jobs. Delete works for every state except `running`.
- Delete: same lock dance, then `DELETE`.
- `retry_all` / `delete_all` take `state:` of `failing`, `expired` or `scheduled`; anything else
  raises `ArgumentError` (rendered as 422). Running jobs are skipped by the lock.
- Ordering: lists sort by `run_at, id` (as que-web), `finished` by `finished_at desc`, `expired`
  by `expired_at desc`.

### Routes and controller

Inside `namespace :v1`, always drawn; with no `AtomicAdmin.job_adapter` set they answer 404:

```
GET    /api/admin/v1/jobs/stats                -> { states: [...], stats: {...} }
GET    /api/admin/v1/jobs?state=&search=&page= -> { jobs: [...], total:, page:, per_page: }
GET    /api/admin/v1/jobs/:id                  -> { job: {...} }   (404 if nil)
POST   /api/admin/v1/jobs/:id/retry            -> { job: {...} } or 409 { type: "conflict", message: }
DELETE /api/admin/v1/jobs/:id                  -> 200 { id: } or 409
POST   /api/admin/v1/jobs/retry_all?state=     -> { count: n }
POST   /api/admin/v1/jobs/delete_all?state=    -> { count: n }
```

- `AtomicAdmin::V1::JobsController < AdminController` (admin JWT required) and the
  `AtomicAdmin::Api::Admin::V1::JobsController` alias, matching the existing layout.
- `state` missing or unknown on `index` → 422.
- 409 covers "running or already gone" for retry/delete; the message says which when the adapter
  can tell, otherwise "Job is running or no longer exists".
- `per_page` fixed at 25 from the controller (my call: que-web's 10 is small for a table).

Adapter methods are `retry_job`/`delete_job` (`retry` is a Ruby keyword); the retry route maps to
the `retry_job` action. Delete answers 200 with the id rather than 204, because Skipper's API
client parses every DELETE response as JSON. Que doesn't record when a job was enqueued, so the
job hash has no `enqueued_at`.

### Docs and version

- New `docs/jobs.md` (configuring the adapter, the states, writing an adapter) linked from the
  README's Documentation list.
- Bump the minor version (2.6.0).

## Skipper

### Permissions

- `remote:read:jobs` for viewing, `remote:write:jobs` for retry/delete (single and all). Existing
  roles already cover them via `remote:read:all` / `remote:write:all`; no seed changes.
- `BackendSerializer` adds `jobs: { read:, write: }` beside applications/sites/platforms, so the
  frontend hides action buttons without write.

### Proxy

`Api::V1::JobsController < Api::V1::BackendResourceController`, `namespace "jobs"`:

- `index`, `show` guarded `remote:read:jobs`; `stats` (custom action) guarded `remote:read:jobs`.
- `retry`, `destroy`, `retry_all`, `delete_all` guarded `remote:write:jobs`.
- Passes `state`, `search`, `page` through on index; status codes pass through (404 from older
  gems, 409, 422).

Routes under `backends/:backend_id`: `resources :jobs, only: [:index, :show, :destroy]` with
`collection { get :stats; post :retry_all; post :delete_all }` and `member { post :retry }`.

### Frontend

- **Jobs** link in `BackendResourcesNavigation`, between Platforms and About, shown only with
  `jobs.read`.
- Routes:
  - `:backendSlug/jobs` → dashboard: a stat card per state (from `states`, in order), each
    linking to its list; failing and expired visually emphasized when non-zero; a job-class
    search box that filters the counts.
  - `:backendSlug/jobs/:state` → list: table with next run (relative, past-due flag), failures,
    job class, queue, args (truncated), last error (truncated); row links to detail; per-row
    Retry and Delete with write; Retry all / Delete all with a confirm dialog naming the count,
    shown for failing, expired and scheduled; pager; search box (kept in the URL).
  - `:backendSlug/jobs/:state/:id` (or `jobs/job/:id`, builder's call) → detail: all fields,
    pretty-printed args, error message and backtrace, Retry and Delete.
- After an action: a banner with the result (atomic-elements has no toast) (including "skipped, it's running" on 409) and refetch
  stats and the list.
- A backend that 404s on `jobs/stats` shows "This backend doesn't report jobs yet." (as About
  does).
- Built from atomic-elements components per CLAUDE.md.

### What's new

An entry in `changelog.ts` for the next release: Jobs tab per backend — see failing and expired
jobs and retry them.

## Left to the builder

- Exact atomic-elements components (table, stat cards, confirm dialog, banner), from the storybook
  docs.
- Query hook names and file layout, following existing Skipper hooks.
- Detail route shape.
- Test layout in each repo, within the testing decisions below.

## Testing

- The gem's dummy app is SQLite, and the Que adapter needs Postgres (`pg_locks`, advisory locks,
  jsonb). My call: add `pg` and `que` (~> 2.2) to the Gemfile's development/test group, not the
  gemspec. Adapter tests connect to a separate Postgres database from `QUE_TEST_DATABASE_URL`,
  load Que's migration there, and are skipped when it isn't set, so the rest of the suite stays
  SQLite-only. The tests cover state classification, search across wrapped ActiveJob classes,
  and retry/delete skipping a job locked from a second connection.
- The controller is tested with a fake in-memory adapter (the SQLite suite), including the routes
  not being drawn without an adapter.
- Skipper: request specs for the proxy's guards and pass-through statuses; frontend specs as for
  About.
