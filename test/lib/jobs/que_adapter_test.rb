require "test_helper"

# Runs against a real Postgres database, because the adapter relies on
# advisory locks, pg_locks and jsonb. Set QUE_TEST_DATABASE_URL to run it, e.g.
#   createdb atomic_admin_que_test
#   QUE_TEST_DATABASE_URL=postgres://localhost/atomic_admin_que_test bin/rails test test/lib/jobs/que_adapter_test.rb
class QueAdapterTest < ActiveSupport::TestCase
  URL = ENV.fetch("QUE_TEST_DATABASE_URL", nil)

  self.use_transactional_tests = false

  def self.connect_que
    @connect_que ||= begin
      require "pg"
      require "que"
      conn = PG.connect(URL)
      conn.exec("SET client_min_messages TO warning")
      Que.connection_proc = proc { |&block| block.call(conn) }
      Que.singleton_class.prepend(ExecuteSpy)
      Que.migrate!(version: 7)
      true
    end
  end

  setup do
    skip "set QUE_TEST_DATABASE_URL to run" if URL.blank?

    self.class.connect_que
    Que.execute("TRUNCATE que_jobs")
  end

  teardown do
    [@locker, @other_db_locker].compact.each do |conn|
      conn.exec("SELECT pg_advisory_unlock_all()")
      conn.close
    end
  end

  # Records the SQL of every Que.execute call made inside `record`.
  module ExecuteSpy
    class << self
      attr_accessor :calls
    end

    def execute(sql, *rest)
      ExecuteSpy.calls&.push(sql)
      super
    end
  end

  def record_executes
    ExecuteSpy.calls = []
    yield
    ExecuteSpy.calls
  ensure
    ExecuteSpy.calls = nil
  end

  def adapter
    @adapter ||= AtomicAdmin::Jobs::QueAdapter.new
  end

  def insert_job(job_class:, error_count: 0, expired_at: nil, finished_at: nil, run_at: Time.now, args: [])
    Que.execute(<<~SQL, [job_class, error_count, expired_at, finished_at, run_at, args]).first[:id]
      INSERT INTO que_jobs (job_class, error_count, expired_at, finished_at, run_at, args, job_schema_version)
      VALUES ($1, $2, $3, $4, $5, $6, 2)
      RETURNING id
    SQL
  end

  # Holds the job's advisory lock from a second connection, as a Que worker
  # does while it runs the job.
  def lock(id)
    @locker ||= PG.connect(URL)
    @locker.exec_params("SELECT pg_advisory_lock($1)", [id])
  end

  def advisory_locks_held_by_adapter
    Que.execute(<<~SQL).first[:count]
      SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND pid = pg_backend_pid()
    SQL
  end

  test "classifies each job into one state" do
    ids = {
      scheduled: insert_job(job_class: "A"),
      failing: insert_job(job_class: "B", error_count: 2),
      expired: insert_job(job_class: "C", error_count: 15, expired_at: Time.now),
      finished: insert_job(job_class: "D", finished_at: Time.now),
      running: insert_job(job_class: "E", error_count: 1),
    }
    lock(ids[:running])

    assert_equal({ "running" => 1, "scheduled" => 1, "failing" => 1, "expired" => 1, "finished" => 1 }, adapter.stats)
    ids.each { |state, id| assert_equal state.to_s, adapter.job(id.to_s)["state"] }
  end

  test "lists jobs in a state, and stats count only matching jobs when searching" do
    insert_job(job_class: "SyncRosterJob", error_count: 1)
    insert_job(job_class: "OtherJob", error_count: 1)
    running = insert_job(job_class: "SyncRosterJob", error_count: 1)
    lock(running)

    assert_equal(
      { "running" => 1, "scheduled" => 0, "failing" => 1, "expired" => 0, "finished" => 0 },
      adapter.stats(search: "ROSTER"),
    )
    assert_equal [running.to_s], adapter.jobs(state: "running")[:jobs].map { _1["id"] }
    assert_equal %w[SyncRosterJob OtherJob], adapter.jobs(state: "failing")[:jobs].map { _1["job_class"] }
  end

  test "returns the job hash with detail fields" do
    id = insert_job(job_class: "A", error_count: 1, args: [1, { "a" => "b" }])

    listed = adapter.jobs(state: "failing")[:jobs].first
    assert_equal(
      %w[id job_class queue priority state run_at error_count last_error_message args kwargs],
      listed.keys,
    )
    assert_equal [id.to_s, "A", "default", 100, 1, [1, { "a" => "b" }], {}],
                 listed.values_at("id", "job_class", "queue", "priority", "error_count", "args", "kwargs")
    assert_equal(
      listed.keys + %w[last_error_backtrace expired_at finished_at],
      adapter.job(id.to_s).keys,
    )
  end

  test "orders by run_at, finished by finished_at desc and expired by expired_at desc" do
    later = insert_job(job_class: "Later", error_count: 1, run_at: 1.hour.from_now)
    sooner = insert_job(job_class: "Sooner", error_count: 1, run_at: 1.hour.ago)
    old_finish = insert_job(job_class: "F1", finished_at: 2.hours.ago)
    new_finish = insert_job(job_class: "F2", finished_at: 1.hour.ago)
    old_expiry = insert_job(job_class: "E1", error_count: 15, expired_at: 2.hours.ago)
    new_expiry = insert_job(job_class: "E2", error_count: 15, expired_at: 1.hour.ago)

    ids = ->(state) { adapter.jobs(state: state)[:jobs].map { _1["id"].to_i } }
    assert_equal [sooner, later], ids.call("failing")
    assert_equal [new_finish, old_finish], ids.call("finished")
    assert_equal [new_expiry, old_expiry], ids.call("expired")
  end

  test "shows the ActiveJob class and arguments of wrapped jobs, and searches by them" do
    id = insert_job(job_class: "ActiveJob::QueueAdapters::QueAdapter::JobWrapper",
                    error_count: 1, args: [{ "job_class" => "SyncRosterJob", "arguments" => [42] }])
    job = adapter.jobs(state: "failing", search: "roster")[:jobs].first
    assert_equal [id.to_s, "SyncRosterJob", [42]], job.values_at("id", "job_class", "args")
  end

  test "search matches %, _ and quotes literally" do
    insert_job(job_class: "Foo_Bar", error_count: 1)
    insert_job(job_class: "FooXBar", error_count: 1)
    assert_equal ["Foo_Bar"], adapter.jobs(state: "failing", search: "o_B")[:jobs].map { _1["job_class"] }
    assert_equal 0, adapter.jobs(state: "failing", search: "%'")[:total]
    assert_equal 0, adapter.jobs(state: "failing", search: "\\")[:total]
    assert_equal 0, adapter.jobs(state: "failing", search: "%")[:total]
  end

  test "pages with a total" do
    30.times { insert_job(job_class: "A", error_count: 1) }
    page = adapter.jobs(state: "failing", page: 2, per_page: 25)
    assert_equal [5, 30], [page[:jobs].size, page[:total]]
    assert_empty adapter.jobs(state: "failing", page: 3, per_page: 25)[:jobs]
  end

  test "a page far past the end is empty with the real total" do
    insert_job(job_class: "A", error_count: 1)
    assert_equal({ jobs: [], total: 1 }, adapter.jobs(state: "failing", page: 10**20, per_page: 25))
  end

  test "retry runs an expired job now and keeps its error count" do
    id = insert_job(job_class: "A", error_count: 15, expired_at: Time.now, run_at: 1.day.from_now)
    assert adapter.retry_job(id.to_s)
    job = adapter.job(id.to_s)
    assert_equal ["failing", 15], job.values_at("state", "error_count")
    assert_in_delta Time.now, Time.parse(job["run_at"].to_s), 5
  end

  test "retry refuses running and finished jobs; delete refuses running ones" do
    running = insert_job(job_class: "A", error_count: 1)
    finished = insert_job(job_class: "B", finished_at: Time.now)
    lock(running)
    assert_not adapter.retry_job(running.to_s)
    assert_not adapter.retry_job(finished.to_s)
    assert_not adapter.delete_job(running.to_s)
    assert adapter.delete_job(finished.to_s)
    assert_nil adapter.job(finished.to_s)
    assert_equal "running", adapter.job(running.to_s)["state"]
  end

  test "bulk actions skip running jobs and count only what changed" do
    ids = 3.times.map { insert_job(job_class: "A", error_count: 1, run_at: 1.day.from_now) }
    other = insert_job(job_class: "B", error_count: 15, expired_at: Time.now)
    lock(ids.first)
    assert_equal 2, adapter.retry_all(state: "failing")
    assert_in_delta 1.day.from_now, Time.parse(adapter.job(ids.first.to_s)["run_at"].to_s), 5
    assert_equal 2, adapter.delete_all(state: "failing")
    assert_equal [ids.first, other].map(&:to_s).sort, [adapter.job(ids.first.to_s), adapter.job(other.to_s)].map { _1["id"] }.sort
    assert_raises(ArgumentError) { adapter.delete_all(state: "finished") }
    assert_raises(ArgumentError) { adapter.retry_all(state: "running") }
  end

  test "bulk actions run in batches, skip locked jobs in any batch and sum the counts" do
    batched = AtomicAdmin::Jobs::QueAdapter.new(batch_size: 2)
    ids = 7.times.map { insert_job(job_class: "A", error_count: 1, run_at: 1.day.from_now) }
    # The second batch is only locked jobs, which mustn't end the loop early.
    lock(ids[2])
    lock(ids[3])

    statements = record_executes { assert_equal 5, batched.retry_all(state: "failing") }
    assert_operator statements.size, :>=, 4
    [ids[2], ids[3]].each do |id|
      assert_in_delta 1.day.from_now, Time.parse(adapter.job(id.to_s)["run_at"].to_s), 5
    end
    (ids - [ids[2], ids[3]]).each do |id|
      assert_in_delta Time.now, Time.parse(adapter.job(id.to_s)["run_at"].to_s), 5
    end

    assert_equal 5, batched.delete_all(state: "failing")
    assert_equal [ids[2], ids[3]].map(&:to_s), adapter.jobs(state: "running")[:jobs].map { _1["id"] }.sort_by(&:to_i)
    assert_equal 0, advisory_locks_held_by_adapter
  end

  test "a lock from another database or on a two-key advisory id isn't a running job" do
    id = insert_job(job_class: "A", error_count: 1)
    @other_db_locker = PG.connect(URL, dbname: "postgres")
    @other_db_locker.exec_params("SELECT pg_advisory_lock($1)", [id])
    lock_two_key = PG.connect(URL)
    lock_two_key.exec_params("SELECT pg_advisory_lock(0, $1)", [id])

    assert_equal "failing", adapter.job(id.to_s)["state"]
    assert_equal 0, adapter.stats["running"]
  ensure
    lock_two_key&.close
  end

  test "releases every advisory lock it takes" do
    ids = 3.times.map { insert_job(job_class: "A", error_count: 1) }
    adapter.retry_job(ids[0].to_s)
    adapter.retry_all(state: "failing")
    adapter.delete_job(ids[1].to_s)
    adapter.delete_all(state: "failing")
    assert_equal 0, advisory_locks_held_by_adapter
  end

  test "table: reaches the jobs table when the search_path is a tenant schema without it" do
    failing = insert_job(job_class: "SyncRosterJob", error_count: 1)
    expired = insert_job(job_class: "A", error_count: 15, expired_at: Time.now)
    Que.execute("CREATE SCHEMA IF NOT EXISTS que_adapter_tenant")
    Que.execute("SET search_path TO que_adapter_tenant")
    tenanted = AtomicAdmin::Jobs::QueAdapter.new(table: "public.que_jobs")

    assert_raises(PG::UndefinedTable) { adapter.stats }
    assert_equal 1, tenanted.stats["failing"]
    assert_equal [failing.to_s], tenanted.jobs(state: "failing", search: "roster")[:jobs].map { _1["id"] }
    assert_equal "failing", tenanted.job(failing.to_s)["state"]
    assert tenanted.retry_job(failing.to_s)
    assert_equal 1, tenanted.retry_all(state: "expired")
    assert tenanted.delete_job(expired.to_s)
    assert_equal 1, tenanted.delete_all(state: "failing")
    assert_equal 0, tenanted.stats.values.sum
  ensure
    Que.execute("SET search_path TO DEFAULT") if URL.present?
  end

  test "an unknown id is nil, false, false" do
    assert_nil adapter.job("999")
    assert_not adapter.retry_job("999")
    assert_not adapter.delete_job("999")
  end

  test "an id that isn't a positive integer is unknown" do
    ["abc", "", "0", "-1", "1.5", "1 OR 1=1", "99999999999999999999", nil].each do |id|
      assert_nil adapter.job(id), id.inspect
      assert_not adapter.retry_job(id), id.inspect
      assert_not adapter.delete_job(id), id.inspect
    end
  end
end
