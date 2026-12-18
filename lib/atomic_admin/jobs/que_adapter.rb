require "json"

module AtomicAdmin
  module Jobs
    # Job adapter for Que 2 (https://github.com/que-rb/que). Runs SQL through
    # Que.execute, so it uses whatever connection the app gave Que.
    #
    #   config.job_adapter = AtomicAdmin::Jobs::QueAdapter.new
    #
    # `table:` names the jobs table when it isn't on the connection's
    # search_path, e.g. "public.que_jobs" in an app whose requests switch to a
    # tenant schema. It's quoted as an identifier ("schema.table" or "table");
    # queries alias it as que_jobs.
    #
    # A job is running while a Que worker holds its advisory lock. Retry and
    # delete take that lock first (pg_try_advisory_xact_lock, released when the
    # statement's transaction ends, even on error), so they skip running jobs
    # and a worker can't pick a job up halfway through. Bulk actions run in
    # statements of at most `batch_size` jobs, so one statement never holds
    # more locks than that (Postgres' lock table is limited by
    # max_locks_per_transaction).
    class QueAdapter < Adapter
      STATES = %w[running scheduled failing expired finished].freeze

      ACTIVE_JOB_WRAPPER = "ActiveJob::QueueAdapters::QueAdapter::JobWrapper".freeze

      BIGINT_MAX = (2**63) - 1

      # How many jobs one bulk retry/delete statement locks and changes at most.
      BATCH_SIZE = 1000

      # Ids of the jobs Que workers hold locks on (Que's own introspection
      # join), in this database only. Que locks a single bigint key, which
      # Postgres records as objsubid 1.
      RUNNING_CTE = <<~SQL.freeze
        running AS (
          SELECT DISTINCT (classid::bigint << 32) + objid::bigint AS id
          FROM pg_locks
          WHERE locktype = 'advisory'
            AND database = (SELECT oid FROM pg_database WHERE datname = current_database())
            AND objsubid = 1
            AND granted
        )
      SQL

      STATE_SQL = <<~SQL.squish.freeze
        CASE
          WHEN running.id IS NOT NULL THEN 'running'
          WHEN que_jobs.finished_at IS NOT NULL THEN 'finished'
          WHEN que_jobs.expired_at IS NOT NULL THEN 'expired'
          WHEN que_jobs.error_count > 0 THEN 'failing'
          ELSE 'scheduled'
        END
      SQL

      # The state's conditions on the job's own columns, for the bulk states.
      # Running jobs among them are skipped by the lock.
      BULK_PREDICATES = {
        "scheduled" => "que_jobs.finished_at IS NULL AND que_jobs.expired_at IS NULL AND que_jobs.error_count = 0",
        "failing" => "que_jobs.finished_at IS NULL AND que_jobs.expired_at IS NULL AND que_jobs.error_count > 0",
        "expired" => "que_jobs.finished_at IS NULL AND que_jobs.expired_at IS NOT NULL",
      }.freeze

      ORDERS = {
        "finished" => "que_jobs.finished_at DESC, que_jobs.id",
        "expired" => "que_jobs.expired_at DESC, que_jobs.id",
      }.freeze
      DEFAULT_ORDER = "que_jobs.run_at, que_jobs.id".freeze

      LIST_COLUMNS = <<~SQL.squish.freeze
        que_jobs.id, que_jobs.job_class, que_jobs.queue, que_jobs.priority, que_jobs.run_at,
        que_jobs.error_count, que_jobs.last_error_message, que_jobs.args::text AS args,
        que_jobs.kwargs::text AS kwargs
      SQL

      DETAIL_COLUMNS = <<~SQL.squish.freeze
        #{LIST_COLUMNS}, que_jobs.last_error_backtrace, que_jobs.expired_at, que_jobs.finished_at
      SQL

      def initialize(table: "que_jobs", batch_size: BATCH_SIZE)
        super()
        raise ArgumentError, "batch_size must be a positive Integer" unless batch_size.is_a?(Integer) && batch_size.positive?

        @table = quote_table(table)
        @batch_size = batch_size
      end

      def states
        STATES
      end

      def stats(search: nil)
        params = []
        where = search_condition(search, params)
        counts = STATES.map do |state|
          "count(*) FILTER (WHERE #{STATE_SQL} = '#{state}') AS #{state}"
        end
        row = Que.execute(<<~SQL, params).first
          WITH #{RUNNING_CTE}
          SELECT #{counts.join(', ')}
          FROM #{@table} AS que_jobs
          LEFT JOIN running ON running.id = que_jobs.id
          WHERE #{where}
        SQL
        STATES.to_h { |state| [state, row[state.to_sym]] }
      end

      def jobs(state:, search: nil, page: 1, per_page: 25)
        raise ArgumentError, "Unknown state: #{state}" unless STATES.include?(state)

        params = [state]
        from = <<~SQL
          FROM #{@table} AS que_jobs
          LEFT JOIN running ON running.id = que_jobs.id
          WHERE #{STATE_SQL} = $1 AND #{search_condition(search, params)}
        SQL

        total = Que.execute("WITH #{RUNNING_CTE} SELECT count(*) AS total #{from}", params).first[:total]
        offset = ([page.to_i, 1].max - 1) * per_page
        return { jobs: [], total: total } if offset >= total

        rows = Que.execute(<<~SQL, params + [per_page, offset])
          WITH #{RUNNING_CTE}
          SELECT #{LIST_COLUMNS}, #{STATE_SQL} AS state
          #{from}
          ORDER BY #{ORDERS.fetch(state, DEFAULT_ORDER)}
          LIMIT $#{params.size + 1} OFFSET $#{params.size + 2}
        SQL
        { jobs: rows.map { |row| list_hash(row) }, total: total }
      end

      def job(id)
        id = parse_id(id)
        return if id.nil?

        row = Que.execute(<<~SQL, [id]).first
          WITH #{RUNNING_CTE}
          SELECT #{DETAIL_COLUMNS}, #{STATE_SQL} AS state
          FROM #{@table} AS que_jobs
          LEFT JOIN running ON running.id = que_jobs.id
          WHERE que_jobs.id = $1
        SQL
        return if row.nil?

        list_hash(row).merge(
          "last_error_backtrace" => row[:last_error_backtrace],
          "expired_at" => time(row[:expired_at]),
          "finished_at" => time(row[:finished_at]),
        )
      end

      def retry_job(id)
        id = parse_id(id)
        return false if id.nil?

        retry_where("que_jobs.id = $1 AND que_jobs.finished_at IS NULL", [id]).positive?
      end

      def delete_job(id)
        id = parse_id(id)
        return false if id.nil?

        delete_where("que_jobs.id = $1", [id]).positive?
      end

      def retry_all(state:)
        retry_where(bulk_predicate(state))
      end

      def delete_all(state:)
        delete_where(bulk_predicate(state))
      end

      private

      # Retries the jobs matching `where` that aren't running; returns how many.
      def retry_where(where, params = [])
        locked_execute(<<~SQL, where, params)
          UPDATE #{@table} AS que_jobs SET run_at = now(), expired_at = NULL
          FROM locked
          WHERE que_jobs.id = locked.id AND #{where}
          RETURNING que_jobs.id
        SQL
      end

      # Deletes the jobs matching `where` that aren't running; returns how many.
      def delete_where(where, params = [])
        locked_execute(<<~SQL, where, params)
          DELETE FROM #{@table} AS que_jobs
          USING locked
          WHERE que_jobs.id = locked.id AND #{where}
          RETURNING que_jobs.id
        SQL
      end

      # Runs `statement` with a `locked` CTE: the ids of the jobs matching
      # `where` whose advisory lock this connection took, and returns how many
      # rows it changed. A job a worker holds the lock on is left out. The
      # candidates are materialized first so every lock taken is on a matching
      # job; the update or delete checks `where` again on the row as it is
      # once locked.
      #
      # It goes through the matching jobs in id order, @batch_size per
      # statement. Each statement is its own transaction (unless the caller
      # opened one), so its locks are released before the next. Paging by id
      # means locked jobs are passed over, not looked at again, and it stops
      # once a batch finds fewer candidates than it asked for.
      def locked_execute(statement, where, params)
        last_id = 0
        changed = 0
        after = "$#{params.size + 1}"
        limit = "$#{params.size + 2}"
        loop do
          row = Que.execute(<<~SQL, params + [last_id, @batch_size]).first
            WITH candidates AS MATERIALIZED (
              SELECT que_jobs.id FROM #{@table} AS que_jobs
              WHERE #{where} AND que_jobs.id > #{after}::bigint
              ORDER BY que_jobs.id
              LIMIT #{limit}::bigint
            ),
            locked AS MATERIALIZED (
              SELECT id FROM candidates WHERE pg_try_advisory_xact_lock(id)
            ),
            changed AS (
              #{statement}
            )
            SELECT (SELECT count(*) FROM candidates) AS found,
                   (SELECT max(id) FROM candidates) AS last_id,
                   (SELECT count(*) FROM changed) AS changed
          SQL
          changed += row[:changed].to_i
          break if row[:found].to_i < @batch_size

          last_id = row[:last_id].to_i
        end
        changed
      end

      # "schema.table" or "table" as a quoted identifier.
      def quote_table(name)
        parts = name.to_s.split(".", -1)
        unless parts.size.between?(1, 2) && parts.none?(&:empty?)
          raise ArgumentError, "table must be \"table\" or \"schema.table\", got #{name.inspect}"
        end

        parts.map { |part| %("#{part.gsub('"', '""')}") }.join(".")
      end

      def bulk_predicate(state)
        BULK_PREDICATES.fetch(state.to_s) do
          raise ArgumentError, "Bulk actions take one of #{BULK_STATES.join(', ')}, not #{state.inspect}"
        end
      end

      # Appends the search to `params` and returns its condition: a
      # case-insensitive substring of the Que job class or the wrapped
      # ActiveJob class, with LIKE's wildcards matched literally.
      def search_condition(search, params)
        return "TRUE" if search.blank?

        params << search.to_s.gsub(/[\\%_]/) { |char| "\\#{char}" }
        placeholder = "('%' || $#{params.size} || '%')"
        "(que_jobs.job_class ILIKE #{placeholder} OR que_jobs.args #>> '{0,job_class}' ILIKE #{placeholder})"
      end

      def list_hash(row)
        args = JSON.parse(row[:args])
        job_class = row[:job_class]
        if job_class == ACTIVE_JOB_WRAPPER && args.first.is_a?(Hash)
          job_class = args.first["job_class"]
          args = args.first["arguments"]
        end

        {
          "id" => row[:id].to_s,
          "job_class" => job_class,
          "queue" => row[:queue],
          "priority" => row[:priority],
          "state" => row[:state],
          "run_at" => time(row[:run_at]),
          "error_count" => row[:error_count],
          "last_error_message" => row[:last_error_message],
          "args" => args,
          "kwargs" => JSON.parse(row[:kwargs]),
        }
      end

      def time(value)
        value&.utc&.iso8601(6)
      end

      # The id as an Integer, or nil when it can't be a Que job id.
      def parse_id(id)
        return unless id.to_s.match?(/\A[1-9]\d*\z/)

        id = id.to_s.to_i
        id if id <= BIGINT_MAX
      end
    end
  end
end
