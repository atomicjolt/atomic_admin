# Background Jobs

The admin app can show your app's job queue: how many jobs are in each state,
a paged list per state with search by job class, each job's detail, and Retry
and Delete for one job or for a whole state. The gem reads the queue through a
job adapter. It ships one for [Que](https://github.com/que-rb/que) 2, and you
can write your own for another queue.

## Configuring

```ruby
# config/initializers/atomic_admin.rb
AtomicAdmin.configure do |config|
  config.job_adapter = AtomicAdmin::Jobs::QueAdapter.new
end
```

If your app switches schemas per request (e.g. Apartment tenants), the jobs
table usually isn't on the request's search_path. Tell the adapter where it is:

```ruby
config.job_adapter = AtomicAdmin::Jobs::QueAdapter.new(table: "public.que_jobs")
```

`table:` takes `"table"` or `"schema.table"` (default `"que_jobs"`). Only the
jobs table needs it; the running check reads `pg_locks`, a system catalog.

With no adapter set, the jobs API answers 404 (`No job adapter configured`) and
the admin app shows that jobs aren't supported for your app.

The Que adapter runs its SQL through `Que.execute`, so it uses whatever
connection your app gave Que (usually `Que.connection = ActiveRecord`). The gem
doesn't depend on `que`; your app already does. It needs Que's schema at
version 7 (Que 2).

## States

Each job is in exactly one state. The adapter checks them in this order:

| State       | Meaning (Que 2)                                                    |
|-------------|--------------------------------------------------------------------|
| `running`   | a worker holds the job's advisory lock: it has claimed the job (it's running or about to run) |
| `finished`  | `finished_at` is set: the job called `finish` and is kept in the table |
| `expired`   | `expired_at` is set: it ran out of retries and only runs again if retried |
| `failing`   | `error_count > 0`: it failed and will retry on its own at `run_at` |
| `scheduled` | everything else: no errors yet, waiting for `run_at`               |

`scheduled` includes jobs whose `run_at` has passed but that no worker has
picked up yet; the admin app flags those as past due.

For jobs enqueued through ActiveJob, the job class and arguments shown are the
ActiveJob ones, not Que's wrapper (`ActiveJob::QueueAdapters::QueAdapter::JobWrapper`).
Search is a case-insensitive substring of either class name.

## Retry and Delete

- **Retry** sets the job's `run_at` to now and clears `expired_at`, so a worker
  picks it up next. Its `error_count` is left alone. It applies to
  `scheduled`, `failing` and `expired` jobs; a `running` or `finished` job is
  refused (409).
- **Delete** removes the job. It works for every state except `running`
  (409).
- **Retry all** and **Delete all** do the same for every job in one state:
  `scheduled`, `failing` or `expired` (anything else is a 422). Running jobs in
  that state are skipped. The answer is the number of jobs changed.

The Que adapter takes a job's advisory lock (`pg_try_advisory_xact_lock`)
before changing it, the same lock Que's workers take. A job a worker holds is
skipped, and no worker can start a job while it's being changed. The lock is
released when the statement's transaction ends. If you call the adapter inside
your own transaction, the jobs it changed stay locked, and workers skip them,
until that transaction ends.

Retry all and Delete all run in batches of 1,000 jobs, one statement (and
transaction) each, so they never hold more locks at once than that (Postgres
limits how many locks a transaction can hold). Pass `batch_size:` to
`QueAdapter.new` to change it. A very large backlog can take longer than the
admin app waits for an answer: it may then report an error even though the
jobs were changed. Reload to see where things stand.

## Writing an adapter

Subclass `AtomicAdmin::Jobs::Adapter` (`lib/atomic_admin/jobs/adapter.rb`) and
implement every method:

| Method                                             | Returns                                                  |
|----------------------------------------------------|----------------------------------------------------------|
| `states`                                           | the states your queue has, in display order, e.g. `%w[running scheduled failing expired finished]` |
| `stats(search: nil)`                               | `{ "running" => 1, "scheduled" => 40, ... }`, every state present, zeros included |
| `jobs(state:, search: nil, page: 1, per_page: 25)` | `{ jobs: [job, ...], total: Integer }`; a page past the end is `jobs: []` with the real total |
| `job(id)`                                          | the job with detail, or `nil` if there's no such job or the id is malformed |
| `retry_job(id)`                                    | `true`, or `false` if the job is running, finished or gone |
| `delete_job(id)`                                   | `true`, or `false` if the job is running or gone         |
| `retry_all(state:)`                                | the number of jobs retried                               |
| `delete_all(state:)`                               | the number of jobs deleted                               |

`retry_all` and `delete_all` should raise `ArgumentError` for a state outside
`AtomicAdmin::Jobs::BULK_STATES` (`scheduled`, `failing`, `expired`); the
controller already answers 422 for those before calling you. Ids arrive as
strings from the URL; an id your queue can't have should give `nil`/`false`,
not an exception.

A job is a Hash with string keys, ready to render as JSON:

```ruby
{
  "id" => "123",                      # a String, so UUID ids fit too
  "job_class" => "SyncRosterJob",
  "queue" => "default",
  "priority" => 100,
  "state" => "failing",               # one of `states`
  "run_at" => "2026-12-18T17:00:00.000000Z",
  "error_count" => 3,
  "last_error_message" => "Net::ReadTimeout",
  "args" => [42],
  "kwargs" => {},
}
```

`job(id)` adds `"last_error_backtrace"`, `"expired_at"` and `"finished_at"`
(`nil` when not set).

## Running the Que adapter's tests

The adapter's tests need a real Postgres database (advisory locks, `pg_locks`
and jsonb), separate from the dummy app's SQLite one. They're skipped unless
`QUE_TEST_DATABASE_URL` is set:

```bash
createdb atomic_admin_que_test
QUE_TEST_DATABASE_URL=postgres://localhost/atomic_admin_que_test bin/rails test test/lib/jobs/que_adapter_test.rb
```

The tests load Que's schema into that database and empty `que_jobs` before
each test.
