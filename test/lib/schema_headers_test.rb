require "test_helper"

# Skipper shows each interaction's title above its form, so a form's top group
# shouldn't repeat it.
class SchemaHeadersTest < ActiveSupport::TestCase
  # General Settings' schema lists Site.all; the dummy app has no Site model.
  setup do
    @defined_site = !Object.const_defined?(:Site)
    Object.const_set(:Site, Class.new { def self.all = [] }) if @defined_site
  end

  teardown do
    Object.send(:remove_const, :Site) if @defined_site
  end

  def uischema_for(klass)
    klass.new(application_instance: Object.new).uischema
  end

  # Two columns, so each keeps its header.
  test "general settings keeps both column headers" do
    ui = uischema_for(AtomicAdmin::Schema::ApplicationInstanceGeneralSettingsSchema)

    assert_equal "General Settings", ui[:elements][0][:label]
    assert_equal "LTI Key and Secret", ui[:elements][1][:label]
  end

  test "license details has no header" do
    assert_nil uischema_for(AtomicAdmin::Schema::ApplicationInstanceLicenseDetailsSchema)[:label]
  end

  test "trial details has no header" do
    assert_nil uischema_for(AtomicAdmin::Schema::ApplicationInstanceTrialDetailsSchema)[:label]
  end

  test "LTI 1.1 has no header" do
    assert_nil uischema_for(AtomicAdmin::Schema::ApplicationInstanceXmlConfigSchema)[:label]
  end
end
