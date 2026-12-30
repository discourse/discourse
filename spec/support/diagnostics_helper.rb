# frozen_string_literal: true

class MessageBus::TrackedMessage < MessageBus::Message
  def user_ids = ids_in(audience.rule, "user")
  def group_ids = ids_in(audience.rule, "group")
  def client_ids = ids_in(audience.rule, "client")

  private

  def ids_in(rule, type)
    operator, value = rule.first
    return(value.last if value.first == type) if operator == "in"
    return if operator == "everyone"

    value.map { |nested| ids_in(nested, type) }.compact.reduce(operator == "all" ? :& : :|)
  end
end

module MessageBus::DiagnosticsHelper
  def publish(channel, data, to:, **options)
    id = super
    if @tracking && (@channel.nil? || @channel == channel)
      m = MessageBus::TrackedMessage.new(-1, id, channel, data)
      m.audience = audience(to)
      @tracking << m
    end
    id
  end

  def track_publish(channel = nil)
    @channel = channel
    @tracking = tracking = []
    yield
    tracking
  ensure
    @tracking = nil
  end
end

module MessageBus
  extend MessageBus::DiagnosticsHelper
end
