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

    lists = value.map { |nested| ids_in(nested, type) }.compact
    if operator == "all" && lists.size > 1
      raise "the audience requires several #{type} rules at once, use audience.include? instead"
    end

    lists.reduce(:|)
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
