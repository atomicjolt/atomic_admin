module AtomicAdmin
  module Schema
    # A safe, partial view of a secret for display in the admin UI: the first
    # and last `length` characters. Values shorter than `length * 4` are fully
    # masked, so a preview never reveals more than half of a secret.
    def self.secret_preview(value, length: 4)
      return "Not set" if value.blank?
      return "****" if value.length < length * 4

      "#{value.first(length)}...#{value.last(length)}"
    end

    # A JSONForms control for a secret field. The field starts empty (the
    # secret itself is never sent to the client); the message shows a preview
    # of the stored value. Submitting a value replaces it, leaving it blank
    # keeps it. `preview_length` is passed to secret_preview as `length`; any
    # other keyword is merged into the control's props.
    def self.secret_control(path, label:, value:, preview_length: 4, **props)
      {
        type: "Control",
        scope: "#/properties/#{path}",
        options: {
          props: {
            label: label,
            message: "Current secret: #{secret_preview(value, length: preview_length)}",
            **props,
          },
        },
      }
    end
  end
end
