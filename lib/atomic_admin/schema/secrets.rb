module AtomicAdmin
  module Schema
    # A safe, partial view of a secret for display in the admin UI. Values
    # shorter than 16 characters are fully masked so the preview never reveals
    # more than half of a secret.
    def self.secret_preview(value)
      return "Not set" if value.blank?
      return "****" if value.length < 16

      "#{value.first(4)}...#{value.last(4)}"
    end

    # A JSONForms control for a secret field. The field starts empty (the
    # secret itself is never sent to the client); the message shows a preview
    # of the stored value. Submitting a value replaces it, leaving it blank
    # keeps it.
    def self.secret_control(path, label:, value:, **props)
      {
        type: "Control",
        scope: "#/properties/#{path}",
        options: {
          props: {
            label: label,
            message: "Current secret: #{secret_preview(value)}",
            **props,
          },
        },
      }
    end
  end
end
