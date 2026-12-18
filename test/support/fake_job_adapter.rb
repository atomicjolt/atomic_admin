# In-memory job adapter for tests. Records each call's keyword arguments in
# `calls` as { method_name => args }.
class FakeJobAdapter < AtomicAdmin::Jobs::Adapter
  STATES = %w[running scheduled failing expired finished].freeze

  attr_reader :calls, :jobs_by_id
  attr_accessor :locked, :vanish_after_retry

  def initialize(jobs: [], locked: [])
    @jobs_by_id = jobs.to_h { |job| [job["id"], job.stringify_keys] }
    @locked = locked.to_set
    @calls = []
  end

  def states
    STATES
  end

  def stats(search: nil)
    @calls << { stats: { search: search } }
    STATES.to_h { |state| [state, matching(state: state, search: search).size] }
  end

  def jobs(state:, search: nil, page: 1, per_page: 25)
    @calls << { jobs: { state: state, search: search, page: page, per_page: per_page } }
    all = matching(state: state, search: search)
    { jobs: all.slice((page - 1) * per_page, per_page) || [], total: all.size }
  end

  def job(id)
    @calls << { job: id }
    @jobs_by_id[id.to_s]
  end

  def retry_job(id)
    @calls << { retry_job: id }
    return false if @locked.include?(id.to_s) || !@jobs_by_id.key?(id.to_s)

    @jobs_by_id[id.to_s]["state"] = "scheduled"
    @jobs_by_id.delete(id.to_s) if vanish_after_retry
    true
  end

  def delete_job(id)
    @calls << { delete_job: id }
    return false if @locked.include?(id.to_s)

    !@jobs_by_id.delete(id.to_s).nil?
  end

  def retry_all(state:)
    @calls << { retry_all: state }
    ids = matching(state: state).map { |job| job["id"] }
    ids.each { |id| @jobs_by_id[id]["state"] = "scheduled" }
    ids.size
  end

  def delete_all(state:)
    @calls << { delete_all: state }
    ids = matching(state: state).map { |job| job["id"] }
    ids.each { |id| @jobs_by_id.delete(id) }
    ids.size
  end

  private

  def matching(state:, search: nil)
    @jobs_by_id.values.select do |job|
      job["state"] == state && (search.nil? || job["job_class"].to_s.include?(search))
    end
  end
end
