require "test_helper"

# The dummy app has no Application/Site/ApplicationInstance models, so these
# call json_for directly with stand-in records.
class SecretFilteringTest < ActiveSupport::TestCase
  FakeRecord = Struct.new(:attributes) do
    def as_json(*)
      attributes.deep_dup
    end
  end

  def record(attributes)
    FakeRecord.new(attributes)
  end

  def instance_json(attributes, controller_class: AtomicAdmin::V1::ApplicationInstancesController)
    controller = controller_class.new
    controller.define_singleton_method(:request_stats) { |_instance| {} }
    controller.json_for(record(attributes))
  end

  test "applications json_for hides oauth_secret" do
    json = AtomicAdmin::V1::ApplicationsController.new.json_for(record("oauth_secret" => "abcdefghijklmnop", "name" => "a"))

    refute json.key?("oauth_secret")
    assert_equal "abcd...mnop", json["oauth_secret_preview"]
    assert_equal "a", json["name"]
  end

  test "sites json_for hides oauth_secret" do
    json = AtomicAdmin::V1::SitesController.new.send(:json_for, record("oauth_secret" => "abcdefghijklmnop"))

    refute json.key?("oauth_secret")
    assert_equal "abcd...mnop", json["oauth_secret_preview"]
  end

  test "instance json_for hides its secrets and nested ones, keeps lti_secret" do
    json = instance_json({
      "canvas_token" => "abcdefghijklmnop",
      "lti_secret" => "lti-secret-value",
      "application" => { "oauth_secret" => "abcdefghijklmnop" },
      "site" => { "oauth_secret" => "abcdefghijklmnop" },
    })

    refute json.key?("canvas_token")
    assert_equal "abcd...mnop", json["canvas_token_preview"]
    assert_equal "lti-secret-value", json["lti_secret"]
    refute json["application"].key?("oauth_secret")
    assert_equal "abcd...mnop", json["application"]["oauth_secret_preview"]
    refute json["site"].key?("oauth_secret")
  end

  test "instance json_for tolerates a missing site" do
    json = instance_json({ "canvas_token" => nil, "site" => nil })

    assert_nil json["site"]
    assert_equal "Not set", json["canvas_token_preview"]
  end

  test "host subclass secrets are filtered through super" do
    sub = Class.new(AtomicAdmin::V1::ApplicationInstancesController) { secret_attributes :proctorio_secret }
    json = instance_json({ "proctorio_secret" => "abcdefghijklmnop" }, controller_class: sub)

    refute json.key?("proctorio_secret")
    assert_equal "abcd...mnop", json["proctorio_secret_preview"]
  end

  test "instance json_for applies secrets added on a host's Sites override" do
    host_sites = Class.new(AtomicAdmin::V1::SitesController) { secret_attributes :secret }
    original = AtomicAdmin::Api::Admin::V1::SitesController
    AtomicAdmin::Api::Admin::V1.send(:remove_const, :SitesController)
    AtomicAdmin::Api::Admin::V1.const_set(:SitesController, host_sites)

    json = instance_json({ "site" => { "oauth_secret" => "x" * 20, "secret" => "y" * 20 } })

    refute json["site"].key?("secret")
    refute json["site"].key?("oauth_secret")
  ensure
    AtomicAdmin::Api::Admin::V1.send(:remove_const, :SitesController)
    AtomicAdmin::Api::Admin::V1.const_set(:SitesController, original)
  end

  test "admin controller's default json_for filters declared secrets" do
    controller_class = Class.new(AtomicAdmin::V1::AdminController) { secret_attributes :api_key }
    json = controller_class.new.send(:json_for_collection, [record("api_key" => "k" * 20, "name" => "a")])

    refute json.first.key?("api_key")
    assert_equal "kkkk...kkkk", json.first["api_key_preview"]
    assert_equal "a", json.first["name"]
  end
end
