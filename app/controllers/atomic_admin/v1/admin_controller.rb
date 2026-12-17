module AtomicAdmin::V1
  class AdminController < ActionController::API
    include AtomicAdmin::RequireJwtToken
    include AtomicAdmin::SecretAttributes

    before_action :validate_admin_token

    rescue_from ActiveRecord::RecordNotFound, with: :record_not_found
    def record_not_found
      render_error(:not_found)
    end

    protected

    # Declared secret_attributes are replaced with "<name>_preview". Overrides
    # that build their own JSON should call filter_secrets themselves.
    def json_for(resource)
      filter_secrets(resource.as_json, resource)
    end

    def json_for_collection(collection)
      collection.map { |resource| json_for(resource) }
    end

    private

    def render_error(type, message: nil)
      case type
      when :not_found
        [404, { type: "not_found", message: "Record not found" }]
      else
        [500, { type: "unknown", message: "An error occurred" }]
      end => [status, error]

      if message.present?
        error[:message] = message
      end

      render json: error, status: status
    end

    def user_not_authorized(message = "Not Authorized")
      render json: { message: message, }, status: 401
    end
  end
end
