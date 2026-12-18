module AtomicAdmin
  module Jobs
    # States the bulk retry/delete actions accept.
    BULK_STATES = %w[scheduled failing expired].freeze

    autoload :QueAdapter, "atomic_admin/jobs/que_adapter"

    # What the jobs API needs from a job queue. Set an instance as
    # AtomicAdmin.job_adapter. Jobs are Hashes with string keys: id, job_class,
    # queue, priority, state, run_at, error_count, last_error_message, args and
    # kwargs. job(id) adds last_error_backtrace, expired_at and finished_at.
    #
    # The methods are retry_job and delete_job because retry is a Ruby keyword.
    class Adapter
      # Array<String> of the states jobs can be in.
      def states
        raise NotImplementedError, "#{self.class} must implement states"
      end

      # Hash of state => count, with every state present (zeros included).
      def stats(search: nil)
        raise NotImplementedError, "#{self.class} must implement stats"
      end

      # { jobs: Array<Hash>, total: Integer }. page starts at 1; a page past
      # the end returns jobs: [] with the real total.
      def jobs(state:, search: nil, page: 1, per_page: 25)
        raise NotImplementedError, "#{self.class} must implement jobs"
      end

      # The detail Hash, or nil when there is no such job or the id is
      # malformed (never an exception).
      def job(id)
        raise NotImplementedError, "#{self.class} must implement job"
      end

      # true when the job was retried, false when it can't be.
      def retry_job(id)
        raise NotImplementedError, "#{self.class} must implement retry_job"
      end

      # true when the job was deleted, false when it can't be.
      def delete_job(id)
        raise NotImplementedError, "#{self.class} must implement delete_job"
      end

      # Number of jobs retried.
      def retry_all(state:)
        raise NotImplementedError, "#{self.class} must implement retry_all"
      end

      # Number of jobs deleted.
      def delete_all(state:)
        raise NotImplementedError, "#{self.class} must implement delete_all"
      end
    end
  end
end
