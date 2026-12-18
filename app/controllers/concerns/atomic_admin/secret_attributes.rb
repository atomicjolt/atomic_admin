module AtomicAdmin
  # Keeps secrets out of admin API responses and stops blank form values from
  # wiping them on update.
  #
  #   class MyController < AtomicAdmin::V1::ApplicationInstancesController
  #     secret_attributes :proctorio_secret
  #   end
  #
  # Each declared attribute is removed from JSON responses and replaced with a
  # "<name>_preview" (see AtomicAdmin::Schema.secret_preview). On update a
  # missing or "" secret keeps the stored value, a string replaces it and nil
  # (JSON null) clears it. Subclasses add to their parent's list.
  module SecretAttributes
    extend ActiveSupport::Concern

    included do
      class_attribute :secret_attribute_names, instance_writer: false, default: []
    end

    class_methods do
      def secret_attributes(*names)
        self.secret_attribute_names += names.map(&:to_s)
      end
    end

    # Removes each secret from json and adds "<name>_preview". The preview is
    # built from the record when it has the attribute, so it still appears
    # when the model's own as_json already hides the secret; otherwise from
    # the value in json. A secret neither has gets no preview.
    def filter_secrets(json, record = nil, names: self.class.secret_attribute_names)
      return json if json.nil?

      names.each do |name|
        key = [name, name.to_sym].find { |k| json.key?(k) }
        json_value = key.nil? ? nil : json.delete(key)

        if secret_attribute?(record, name)
          json["#{name}_preview"] = AtomicAdmin::Schema.secret_preview(record.public_send(name))
        elsif !key.nil?
          json["#{name}_preview"] = AtomicAdmin::Schema.secret_preview(json_value)
        end
      end

      json
    end

    def secret_params(params, names = self.class.secret_attribute_names)
      params.reject do |key, value|
        names.any? { |name| key == "#{name}_preview" || (key == name && value == "") }
      end
    end

    private

    def secret_attribute?(record, name)
      return false if record.nil?
      return record.has_attribute?(name) if record.respond_to?(:has_attribute?)

      record.respond_to?(name)
    end
  end
end
