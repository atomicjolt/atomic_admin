require "atomic_admin/version"
require "atomic_admin/engine"
require "atomic_admin/jwt_token"
require "atomic_admin/schema"
require "atomic_admin/interaction"
require "atomic_admin/role_capabilities/provider"
require "atomic_admin/filtering"
require "atomic_admin/jobs/adapter"

module AtomicAdmin
  mattr_accessor :admin_jwks_url
  # Name of a JWKS file in the app's config directory, e.g. "admin-jwks.json".
  # config/k8s/ (mounted by External Secrets) is checked first, then config/.
  # When set, the file must exist or the app fails to start
  # (MissingJwksError), and admin_jwks_url isn't used.
  mattr_accessor :admin_jwks_file
  mattr_accessor :audience
  mattr_accessor :internal_secret
  mattr_accessor :application_interactions, default: AtomicAdmin::Interaction::Manager.new
  mattr_accessor :application_instance_interactions, default: AtomicAdmin::Interaction::Manager.new
  mattr_accessor :authenticating_base_controller_class, default: nil
  mattr_accessor :client_id_strategy_before_action, default: nil
  mattr_accessor :platform_guid_strategy_before_action, default: nil

  # Shown as "App Version" on the about endpoint when set.
  mattr_accessor :app_version, default: nil
  mattr_accessor :about_blocks, default: []

  # An AtomicAdmin::Jobs::Adapter that backs the jobs API. Without one the
  # jobs endpoints answer 404.
  mattr_accessor :job_adapter, default: nil

  def self.configure
    yield self
  end

  # Adds to the about endpoint's list. The block gets the list so far as a
  # Hash of label => value and returns the Hash to show, so it can add,
  # change or remove entries. Blocks run in the order they were added.
  #
  #   config.about { |info| info.merge("Commit" => ENV["GIT_SHA"]) }
  def self.about(&block)
    about_blocks << block
    nil
  end

  # Label => value, as strings, with nil values left out.
  def self.about_info
    defaults = {
      "atomic_admin Version" => AtomicAdmin::VERSION,
      "App Version" => app_version,
      "Rails Version" => Rails.version,
      "Ruby Version" => RUBY_VERSION,
      "Environment" => Rails.env.to_s,
    }

    info = about_blocks.reduce(defaults) do |current, block|
      result = block.call(current)
      raise ArgumentError, "An AtomicAdmin.about block must return a Hash, got #{result.class}" unless result.is_a?(Hash)

      result
    end

    info.compact.to_h { |label, value| [label.to_s, value.to_s] }
  end

  def self.about_list
    about_info.map { |label, value| { label: label, value: value } }
  end

  # Called once the app has booted. Raises MissingJwksError when
  # admin_jwks_file is set but the file isn't there, so the app fails to start
  # instead of failing admin requests. Skipped while precompiling assets, since
  # Docker builds don't have the mounted file.
  def self.verify_admin_jwks_file!
    return if admin_jwks_file.blank? || running_assets_task?

    AtomicAdmin::JwtToken::JwksDecoder.find_file!(admin_jwks_file)
  end

  def self.running_assets_task?
    defined?(Rake.application) &&
      Rake.application.top_level_tasks.any? { |task| task.start_with?("assets:") }
  end
end
