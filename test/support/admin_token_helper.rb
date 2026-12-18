# Signs admin tokens the way Skipper does, with a throwaway RSA key whose JWKS
# is written to the dummy app's config directory.
module AdminTokenHelper
  ADMIN_JWKS_FILE = "admin-jwks-helper-test.json".freeze
  ADMIN_AUDIENCE = "test".freeze

  def after_teardown
    if @admin_token_helper_state
      AtomicAdmin.admin_jwks_file = @admin_token_helper_state[:jwks_file]
      AtomicAdmin.audience = @admin_token_helper_state[:audience]
      FileUtils.rm_f(@admin_token_helper_state[:path])
      @admin_token_helper_state = nil
    end
    super
  end

  # Headers carrying a valid admin token. Points AtomicAdmin at the JWKS file
  # and audience for the token; both are restored after the test.
  def admin_headers
    jwk = new_jwk("admin-helper")
    path = File.join(Rails.configuration.paths["config"].existent.first, "k8s", ADMIN_JWKS_FILE)
    @admin_token_helper_state ||= {
      jwks_file: AtomicAdmin.admin_jwks_file,
      audience: AtomicAdmin.audience,
      path: path,
    }
    write_jwks(path, jwk)
    AtomicAdmin.admin_jwks_file = ADMIN_JWKS_FILE
    AtomicAdmin.audience = ADMIN_AUDIENCE

    { "Authorization" => "Bearer #{token_for(jwk)}" }
  end

  def new_jwk(kid)
    JWT::JWK.new(OpenSSL::PKey::RSA.new(2048), { use: "sig", kid: kid })
  end

  def token_for(jwk)
    JWT.encode({ "aud" => ADMIN_AUDIENCE }, jwk.signing_key, "RS256", { kid: jwk[:kid] })
  end

  def write_jwks(path, *jwks)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JWT::JWK::Set.new(jwks).export.to_json)
  end
end
