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

    # A JSON Schema property for a secret. `writeOnly` is the standard keyword
    # for "sent to the server, never returned": the admin client renders it
    # with a secret control that shows the record's "<name>_preview" and can
    # clear it. A missing value keeps the secret, a string replaces it, and
    # null clears it.
    def self.secret_property(type: ["string", "null"])
      { type: type, writeOnly: true }
    end
  end
end
