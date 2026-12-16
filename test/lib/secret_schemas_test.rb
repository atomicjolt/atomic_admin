require "test_helper"

class SecretSchemasTest < ActiveSupport::TestCase
  def find_control(node, scope)
    return node if node[:scope] == scope

    Array(node[:elements]).each do |child|
      found = find_control(child, scope)
      return found if found
    end

    nil
  end

  test "general settings shows canvas_token as a secret and lti_secret read-only" do
    instance = Struct.new(:canvas_token).new("abcdefghijkl")
    ui = AtomicAdmin::Schema::ApplicationInstanceGeneralSettingsSchema.new(application_instance: instance).uischema

    assert_equal "Current secret: abcd...ijkl", find_control(ui, "#/properties/canvas_token").dig(:options, :props, :message)
    assert_equal "Canvas Token", find_control(ui, "#/properties/canvas_token").dig(:options, :props, :label)
    assert_equal true, find_control(ui, "#/properties/lti_secret").dig(:options, :props, :isReadOnly)
  end

  test "xml config shows lti_secret read-only" do
    ui = AtomicAdmin::Schema::ApplicationInstanceXmlConfigSchema.new(application_instance: Object.new).uischema

    assert_equal true, find_control(ui, "#/properties/lti_secret").dig(:options, :props, :isReadOnly)
  end

  test "application update shows oauth_secret preview and drops the old annotation" do
    schema = AtomicAdmin::Schema::AtomicApplicationUpdateSchema.new(Struct.new(:oauth_secret).new(nil))

    assert_nil schema.schema.dig(:properties, :oauth_secret, :secret)
    assert_equal "Current secret: Not set", find_control(schema.uischema, "#/properties/oauth_secret").dig(:options, :props, :message)
  end
end
