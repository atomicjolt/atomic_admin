module AtomicAdmin::V1
  # Background jobs, through AtomicAdmin.job_adapter. Skipper's job queue view
  # uses it.
  class JobsController < AdminController
    PER_PAGE = 25

    before_action :require_adapter

    def stats
      render json: { states: adapter.states, stats: adapter.stats(search: search) }
    end

    def index
      state = params[:state].to_s
      return invalid_state unless adapter.states.include?(state)

      page = [params[:page].to_i, 1].max
      result = adapter.jobs(state: state, search: search, page: page, per_page: PER_PAGE)
      render json: { jobs: result[:jobs], total: result[:total], page: page, per_page: PER_PAGE }
    end

    def show
      job = adapter.job(params[:id])
      return render_error(:not_found) if job.nil?

      render json: { job: job }
    end

    def retry_job
      return conflict("Job is running, finished or no longer exists") unless adapter.retry_job(params[:id])

      job = adapter.job(params[:id])
      return conflict("Job is running, finished or no longer exists") if job.nil?

      render json: { job: job }
    end

    def destroy
      return conflict("Job is running or no longer exists") unless adapter.delete_job(params[:id])

      render json: { id: params[:id] }
    end

    def retry_all
      return invalid_state unless bulk_state?

      render json: { count: adapter.retry_all(state: params[:state]) }
    end

    def delete_all
      return invalid_state unless bulk_state?

      render json: { count: adapter.delete_all(state: params[:state]) }
    end

    private

    def adapter
      AtomicAdmin.job_adapter
    end

    def require_adapter
      render_error(:not_found, message: "No job adapter configured") if adapter.nil?
    end

    def search
      params[:search].presence
    end

    def bulk_state?
      AtomicAdmin::Jobs::BULK_STATES.include?(params[:state].to_s)
    end

    def invalid_state
      render json: { type: "invalid_state", message: "Unknown or unsupported state" }, status: :unprocessable_entity
    end

    def conflict(message)
      render json: { type: "conflict", message: message }, status: :conflict
    end
  end
end
