module AtomicAdmin::Schema
  class AtomicApplicationUpdateSchema
    attr_accessor :application

    # Built by Interaction::JsonForm as `new(application: ...)`.
    def initialize(application:)
      @application = application
    end

    def schema
      {
        type: "object",
        properties: {
          description: {
            type: "string",
          },
          oauth_key: {
            type: ["string", "null"],
          },
          oauth_secret: {
            type: ["string", "null"],
          },
        }
      }
    end

    def uischema
      {
        type: "VerticalLayout",
        elements: [
          {
            type: "Control",
            scope: "#/properties/description",
            options: {
              format: "textarea",
              props: {
                size: "full",
                resize: "vertical"
              }
            }
          },
          {
            type: "Control",
            scope: "#/properties/oauth_key",
          },
          AtomicAdmin::Schema.secret_control(
            :oauth_secret,
            label: "OAuth Secret",
            value: application.oauth_secret,
          ),
        ]
      }
    end
  end
end
