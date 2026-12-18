require "test_helper"

class SecretSchemasTest < ActiveSupport::TestCase
  # General Settings' schema lists Site.all; the dummy app has no Site model.
  setup do
    @defined_site = !Object.const_defined?(:Site)
    Object.const_set(:Site, Class.new { def self.all = [] }) if @defined_site
  end

  teardown do
    Object.send(:remove_const, :Site) if @defined_site
  end

  def find_control(node, scope)
    return node if node[:scope] == scope

    Array(node[:elements]).each do |child|
      found = find_control(child, scope)
      return found if found
    end

    nil
  end

  test "general settings marks canvas_token write-only and lti_secret read-only" do
    settings = AtomicAdmin::Schema::ApplicationInstanceGeneralSettingsSchema.new(
      application_instance: Struct.new(:canvas_token).new("abcdefghijklmnop"),
    )
    control = find_control(settings.uischema, "#/properties/canvas_token")

    assert_equal true, settings.schema.dig(:properties, :canvas_token, :writeOnly)
    assert_equal "Canvas Token", control.dig(:options, :props, :label)
    assert_nil control.dig(:options, :props, :message)
    assert_equal true, find_control(settings.uischema, "#/properties/lti_secret").dig(:options, :props, :isReadOnly)
  end

  test "xml config shows lti_secret read-only" do
    ui = AtomicAdmin::Schema::ApplicationInstanceXmlConfigSchema.new(application_instance: Object.new).uischema

    assert_equal true, find_control(ui, "#/properties/lti_secret").dig(:options, :props, :isReadOnly)
  end

  test "application update marks oauth_secret write-only" do
    schema = AtomicAdmin::Schema::AtomicApplicationUpdateSchema.new(application: Struct.new(:oauth_secret).new(nil))
    control = find_control(schema.uischema, "#/properties/oauth_secret")

    assert_equal true, schema.schema.dig(:properties, :oauth_secret, :writeOnly)
    assert_nil schema.schema.dig(:properties, :oauth_secret, :secret)
    assert_equal "OAuth Secret", control.dig(:options, :props, :label)
    assert_nil control.dig(:options, :props, :message)
  end

  test "application update schema resolves through a jsonform interaction" do
    interaction = AtomicAdmin::Interaction::JsonForm.new(
      key: :update, type: :jsonform, schema: AtomicAdmin::Schema::AtomicApplicationUpdateSchema,
    )
    resolved = interaction.resolve(application: Struct.new(:oauth_secret).new("abcdefghijklmnopqrst"))

    assert_equal true, resolved[:schema].dig(:properties, :oauth_secret, :writeOnly)
  end
end
