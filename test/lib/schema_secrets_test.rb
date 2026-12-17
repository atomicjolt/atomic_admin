require "test_helper"

class SchemaSecretsTest < ActiveSupport::TestCase
  test "secret_preview shows first and last four" do
    assert_equal "abcd...wxyz", AtomicAdmin::Schema.secret_preview("abcdefghijklmnopqrstuvwxyz")
  end

  test "secret_preview masks values under 16 characters" do
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdef")
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdefghi")
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdefghijklmno")
    assert_equal "abcd...mnop", AtomicAdmin::Schema.secret_preview("abcdefghijklmnop")
  end

  test "secret_preview reports blank values as not set" do
    assert_equal "Not set", AtomicAdmin::Schema.secret_preview(nil)
    assert_equal "Not set", AtomicAdmin::Schema.secret_preview("")
  end

  test "secret_control builds a control with the preview message" do
    control = AtomicAdmin::Schema.secret_control(
      :proctorio_secret, label: "Proctorio Secret", value: "abcdefghijklmnop", isReadOnly: true,
    )

    assert_equal "Control", control[:type]
    assert_equal "#/properties/proctorio_secret", control[:scope]
    assert_equal "Proctorio Secret", control.dig(:options, :props, :label)
    assert_equal "Current secret: abcd...mnop", control.dig(:options, :props, :message)
    assert_equal true, control.dig(:options, :props, :isReadOnly)
  end

  test "secret_preview shows a custom number of characters from each end" do
    assert_equal "ab...yz", AtomicAdmin::Schema.secret_preview("abcdefghijklmnopqrstuvwxyz", length: 2)
  end

  test "secret_preview masks values that would reveal more than half at a custom length" do
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdefg", length: 2)
    assert_equal "ab...gh", AtomicAdmin::Schema.secret_preview("abcdefgh", length: 2)
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdefghijklmnopqrstuvw", length: 6)
  end

  test "secret_control passes preview_length to the preview and not to the props" do
    control = AtomicAdmin::Schema.secret_control(
      :api_key, label: "API Key", value: "abcdefghijklmnopqrstuvwxyz", preview_length: 2,
    )

    assert_equal "Current secret: ab...yz", control.dig(:options, :props, :message)
    refute control.dig(:options, :props).key?(:preview_length)
  end
end
