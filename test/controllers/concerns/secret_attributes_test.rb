require "test_helper"

class SecretAttributesTest < ActiveSupport::TestCase
  setup do
    @klass = Class.new do
      include AtomicAdmin::SecretAttributes
      secret_attributes :canvas_token, :oauth_secret
    end
    @controller = @klass.new
  end

  test "filter_secrets replaces secrets with previews" do
    json = { "canvas_token" => "abcdefghijklmnop", "nickname" => "x" }
    result = @controller.filter_secrets(json)

    refute result.key?("canvas_token")
    assert_equal "abcd...mnop", result["canvas_token_preview"]
    assert_equal "x", result["nickname"]
  end

  test "filter_secrets handles symbol keys" do
    result = @controller.filter_secrets({ canvas_token: "abcdefghijklmnop" })

    refute result.key?(:canvas_token)
    assert_equal "abcd...mnop", result["canvas_token_preview"]
  end

  test "filter_secrets skips names that are not in the hash" do
    result = @controller.filter_secrets({ "nickname" => "x" })

    refute result.key?("canvas_token_preview")
  end

  test "filter_secrets returns nil for nil" do
    assert_nil @controller.filter_secrets(nil)
  end

  test "secret_params drops blank secrets and preview keys, keeps real values" do
    params = ActionController::Parameters.new(
      canvas_token: "",
      oauth_secret: "new-secret",
      canvas_token_preview: "abcd...mnop",
      nickname: "x",
    ).permit!
    result = @controller.secret_params(params)

    refute result.key?("canvas_token")
    refute result.key?("canvas_token_preview")
    assert_equal "new-secret", result["oauth_secret"]
    assert_equal "x", result["nickname"]
  end

  test "secret_params keeps nil so the secret is cleared" do
    params = ActionController::Parameters.new(canvas_token: nil).permit!
    result = @controller.secret_params(params)

    assert result.key?("canvas_token")
    assert_nil result["canvas_token"]
  end

  test "subclasses extend without mutating the parent list" do
    sub = Class.new(@klass) { secret_attributes :proctorio_secret }

    assert_equal %w[canvas_token oauth_secret proctorio_secret], sub.secret_attribute_names
    assert_equal %w[canvas_token oauth_secret], @klass.secret_attribute_names
  end
end
