require "test_helper"

class AboutControllerTest < ActionDispatch::IntegrationTest
  # The body is covered by AboutTest; there's no JWKS fixture to sign a
  # valid token with. A missing token raises MissingTokenError (a 500) on
  # every admin endpoint, so this sends an invalid one.
  test "refuses an invalid admin token" do
    get "/atomic_admin/api/admin/v1/about", headers: { "Authorization" => "Bearer not-a-jwt" }

    assert_response :unauthorized
  end
end
