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

  test "secret_preview shows a custom number of characters from each end" do
    assert_equal "ab...yz", AtomicAdmin::Schema.secret_preview("abcdefghijklmnopqrstuvwxyz", length: 2)
  end

  test "secret_preview masks values that would reveal more than half at a custom length" do
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdefg", length: 2)
    assert_equal "ab...gh", AtomicAdmin::Schema.secret_preview("abcdefgh", length: 2)
    assert_equal "****", AtomicAdmin::Schema.secret_preview("abcdefghijklmnopqrstuvw", length: 6)
  end

  test "secret_property marks the property write-only" do
    assert_equal({ type: ["string", "null"], writeOnly: true }, AtomicAdmin::Schema.secret_property)
    assert_equal({ type: "string", writeOnly: true }, AtomicAdmin::Schema.secret_property(type: "string"))
  end

  test "secret_control is gone" do
    refute AtomicAdmin::Schema.respond_to?(:secret_control)
  end
end
