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
  # blank or missing secret keeps the stored value; only a real value replaces
  # it. Subclasses add to their parent's list.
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

    def filter_secrets(json, names = self.class.secret_attribute_names)
      return json if json.nil?

      names.each do |name|
        key = [name, name.to_sym].find { |k| json.key?(k) }
        next if key.nil?

        json["#{name}_preview"] = AtomicAdmin::Schema.secret_preview(json.delete(key))
      end

      json
    end

    def secret_params(params, names = self.class.secret_attribute_names)
      params.reject do |key, value|
        names.any? { |name| key == "#{name}_preview" || (key == name && value.blank?) }
      end
    end
  end
end
