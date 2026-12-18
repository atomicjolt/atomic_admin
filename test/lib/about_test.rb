require "test_helper"

class AboutTest < ActiveSupport::TestCase
  setup do
    @app_version = AtomicAdmin.app_version
    @about_blocks = AtomicAdmin.about_blocks.dup
  end

  teardown do
    AtomicAdmin.app_version = @app_version
    AtomicAdmin.about_blocks = @about_blocks
  end

  test "defaults list the gem, Rails, Ruby and environment" do
    assert_equal ["atomic_admin Version", "Rails Version", "Ruby Version", "Environment"], AtomicAdmin.about_info.keys
    assert_equal AtomicAdmin::VERSION, AtomicAdmin.about_info["atomic_admin Version"]
  end

  test "app_version adds App Version after the gem" do
    AtomicAdmin.app_version = "27.01.3"

    assert_equal(
      ["atomic_admin Version", "App Version", "Rails Version", "Ruby Version", "Environment"],
      AtomicAdmin.about_info.keys,
    )
  end

  test "about blocks run in order on the previous result" do
    AtomicAdmin.about { |info| info.merge("Commit" => "abc123") }
    AtomicAdmin.about { |info| info.except("Ruby Version").merge("Commit" => "#{info['Commit']}!") }

    assert_equal "abc123!", AtomicAdmin.about_info["Commit"]
    assert_not AtomicAdmin.about_info.key?("Ruby Version")
  end

  test "nil values are dropped and others become strings" do
    AtomicAdmin.about { |info| info.merge("Workers" => 3, "Region" => nil) }

    assert_equal "3", AtomicAdmin.about_info["Workers"]
    assert_not AtomicAdmin.about_info.key?("Region")
  end

  test "a block that doesn't return a Hash raises a clear error" do
    AtomicAdmin.about { |_info| nil }

    error = assert_raises(ArgumentError) { AtomicAdmin.about_info }
    assert_match "AtomicAdmin.about", error.message
  end

  test "about_list keeps the order as label/value pairs" do
    AtomicAdmin.app_version = "1.0"

    assert_equal({ label: "App Version", value: "1.0" }, AtomicAdmin.about_list[1])
  end
end
