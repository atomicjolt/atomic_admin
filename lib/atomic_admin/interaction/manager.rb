module AtomicAdmin::Interaction
  class Manager
    include Enumerable

    INTERACTIONS = {
      analytics: AtomicAdmin::Interaction::Analytics,
      jsonform: AtomicAdmin::Interaction::JsonForm,
      resource: AtomicAdmin::Interaction::Resource,
      launch: AtomicAdmin::Interaction::Launch,
      readonly: AtomicAdmin::Interaction::Readonly,
      capabilities: AtomicAdmin::Interaction::Capabilities,
    }.freeze

    def initialize
      @interactions = {}
      @curr_index = 0
    end

    def each(&block)
      @interactions.each do |key, interaction|
        block.call(key, interaction)
      end
    end

    def add(key, type:, **kwargs)
      interaction_cls = INTERACTIONS[type] || AtomicAdmin::Interaction::Base

      interaction = interaction_cls.new(key:, type:, order: @curr_index, **kwargs)
      @interactions[key] = interaction
      @curr_index += 1

      nil
    end

    # Adds interactions under a heading in the admin app's nav:
    #
    #   inter.group("Access Control") do |group|
    #     group.add(:access_control, type: :access_control, title: "App Admins")
    #   end
    #
    # The group shows where its first interaction was added, even if `group`
    # is called again with the same title later.
    def group(title)
      yield Group.new(self, title)
      nil
    end

    # What `group` yields: `add` tags each interaction with the group.
    class Group
      def initialize(manager, title)
        @manager = manager
        @title = title
      end

      def add(key, type:, **kwargs)
        @manager.add(key, type:, group: @title, **kwargs)
      end

      def group(*)
        raise ArgumentError, "Groups can't be nested"
      end
    end

    def get(key)
      @interactions[key]
    end

    def [](key)
      @interactions[key]
    end

    def tap
      yield self
      self
    end

    def for_type(type)
      @interactions.values.select { |interaction| interaction.type == type }
    end


    def resolve(**kwargs)
      # A group's interactions sit together, where its first one was added.
      group_positions = {}
      @interactions.values.sort_by(&:order).each do |interaction|
        group_positions[interaction.group] ||= interaction.order if interaction.group
      end
      sorted = @interactions.sort_by do |_key, interaction|
        [interaction.group ? group_positions[interaction.group] : interaction.order, interaction.order]
      end
      sorted.map do |key, interaction|
        interaction.resolve(**kwargs)
      end
    end
  end
end
