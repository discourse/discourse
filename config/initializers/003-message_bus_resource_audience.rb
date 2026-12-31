# frozen_string_literal: true

# MessageBus checks group IDs captured when the poll opened. For protected
# payloads a server-issued group also identifies the resource to check now.
# Both backlog and live delivery go through Client#allowed?.
module MessageBus::ResourceAudience
  PREFIX = "resource/"
  @checks = {}

  def self.register(name, &check)
    @checks[name] = check
  end

  def self.group(name, id)
    "#{PREFIX}#{name}/#{id}"
  end

  # The first address selects the delivery check. The remaining addresses
  # shortlist other subscribers who must pass the same check.
  def self.address(name, id, also: [])
    { group_ids: [group(name, id), *also] }
  end

  def self.allowed?(group, user_id, stream, data = nil)
    return false unless user_id
    _, name, id = group.split("/", 3)
    check = @checks[name]
    return false unless check

    user = User.find_by(id: user_id, active: true)
    user && !user.suspended? && check.call(user.guardian, id.to_i, stream, data)
  end

  module Client
    def allowed?(message)
      return false unless super
      group = message.group_ids&.first
      unless group.is_a?(String) && group.start_with?(MessageBus::ResourceAudience::PREFIX)
        return true
      end
      return false unless user_id && site_id

      Rails.application.executor.wrap do
        RailsMultisite::ConnectionManagement.with_connection(site_id) do
          !!MessageBus::ResourceAudience.allowed?(group, user_id, message.channel, message.data)
        end
      end
    end
  end
end

MessageBus::Client.prepend(MessageBus::ResourceAudience::Client)
