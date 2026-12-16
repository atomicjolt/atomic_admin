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
end
