require "test_helper"

class JobsControllerTest < ActionDispatch::IntegrationTest
  include AdminTokenHelper

  setup do
    @original_adapter = AtomicAdmin.job_adapter
    @adapter = FakeJobAdapter.new(
      jobs: [
        { "id" => "1", "job_class" => "SyncJob", "state" => "failing" },
        { "id" => "2", "job_class" => "SyncJob", "state" => "expired" },
        { "id" => "3", "job_class" => "OtherJob", "state" => "running" },
      ],
      locked: ["3"],
    )
    AtomicAdmin.job_adapter = @adapter
  end

  teardown do
    AtomicAdmin.job_adapter = @original_adapter
  end

  test "404s when no adapter is configured" do
    AtomicAdmin.job_adapter = nil
    get "/atomic_admin/api/admin/v1/jobs/stats", headers: admin_headers
    assert_response :not_found
    assert_equal "No job adapter configured", response.parsed_body["message"]
  end

  test "refuses an invalid admin token" do
    get "/atomic_admin/api/admin/v1/jobs/stats", headers: { "Authorization" => "Bearer not-a-jwt" }
    assert_response :unauthorized
  end

  test "stats lists the adapter's states and counts" do
    get "/atomic_admin/api/admin/v1/jobs/stats", params: { search: "Sync" }, headers: admin_headers
    assert_equal %w[running scheduled failing expired finished], response.parsed_body["states"]
    assert_equal({ search: "Sync" }, @adapter.calls.last[:stats])
  end

  test "index pages jobs in a state" do
    get "/atomic_admin/api/admin/v1/jobs", params: { state: "failing", page: "2" }, headers: admin_headers
    assert_equal 2, response.parsed_body["page"]
    assert_equal 25, response.parsed_body["per_page"]
    assert_equal({ state: "failing", search: nil, page: 2, per_page: 25 }, @adapter.calls.last[:jobs])
  end

  test "index treats a page below 1 or not a number as page 1" do
    %w[0 -1 abc].each do |page|
      get "/atomic_admin/api/admin/v1/jobs", params: { state: "failing", page: }, headers: admin_headers
      assert_equal 1, response.parsed_body["page"]
    end
  end

  test "index rejects a missing or unknown state" do
    get "/atomic_admin/api/admin/v1/jobs", params: { state: "bogus" }, headers: admin_headers
    assert_response :unprocessable_entity
    assert_equal "invalid_state", response.parsed_body["type"]

    get "/atomic_admin/api/admin/v1/jobs", headers: admin_headers
    assert_response :unprocessable_entity
  end

  test "show returns the job" do
    get "/atomic_admin/api/admin/v1/jobs/1", headers: admin_headers
    assert_response :ok
    assert_equal "1", response.parsed_body.dig("job", "id")
  end

  test "show 404s for an unknown job" do
    get "/atomic_admin/api/admin/v1/jobs/999", headers: admin_headers
    assert_response :not_found
  end

  test "retry returns the job" do
    post "/atomic_admin/api/admin/v1/jobs/1/retry", headers: admin_headers
    assert_response :ok
    assert_equal "1", response.parsed_body.dig("job", "id")
  end

  test "retry and delete answer 409 when the adapter can't" do
    post "/atomic_admin/api/admin/v1/jobs/3/retry", headers: admin_headers
    assert_response :conflict
    delete "/atomic_admin/api/admin/v1/jobs/3", headers: admin_headers
    assert_response :conflict
  end

  test "retry answers 409 when the job is gone by the time it is re-read" do
    @adapter.vanish_after_retry = true
    post "/atomic_admin/api/admin/v1/jobs/1/retry", headers: admin_headers
    assert_response :conflict
    assert_equal "conflict", response.parsed_body["type"]
  end

  test "delete returns the id" do
    delete "/atomic_admin/api/admin/v1/jobs/2", headers: admin_headers
    assert_response :ok
    assert_equal "2", response.parsed_body["id"]
  end

  test "bulk actions take only bulk states" do
    post "/atomic_admin/api/admin/v1/jobs/retry_all", params: { state: "expired" }, headers: admin_headers
    assert_equal 1, response.parsed_body["count"]
    post "/atomic_admin/api/admin/v1/jobs/delete_all", params: { state: "running" }, headers: admin_headers
    assert_response :unprocessable_entity
  end
end
