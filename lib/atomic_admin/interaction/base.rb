module AtomicAdmin::Interaction
  class Base
    attr_accessor :key, :type, :key, :title, :icon, :order, :data, :permissions, :group

    def initialize(key:, type:, title: nil, icon: nil, order: 0, permissions: [], group: nil, **kwargs)
      @key = key
      @group = group
      @type = type
      @title = title
      @icon = icon
      @order = order
      @permissions = permissions
      @data = kwargs
    end

    def resolve(**kwargs)
      hash = {
        key: key,
        type: type,
        title: title,
        icon: icon,
        permissions: permissions,
      }
      # Only when set, so ungrouped output is unchanged for older admin apps.
      hash[:group] = group if group
      hash
    end
  end
end
