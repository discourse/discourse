# frozen_string_literal: true

module MessageBus::DiagnosticsHelper
  def publish(channel, data, opts = nil)
    id = super(channel, data, opts)
    if @tracking && (@channel.nil? || @channel == channel)
      m = MessageBus::Message.new(-1, id, channel, data)
      m.user_ids = opts[:user_ids] if opts
      m.group_ids = opts[:group_ids] if opts
      m.client_ids = opts[:client_ids] if opts
      @tracking << m
    end
    id
  end

  def client_for(user)
    env = Rack::MockRequest.env_for(Discourse.base_url)
    env[Auth::DefaultCurrentUserProvider::CURRENT_USER_KEY] = user
    MessageBus::Client.new(
      client_id: SecureRandom.hex,
      site_id: site_id_lookup.call(env),
      user_id: user_id_lookup.call(env),
      group_ids: group_ids_lookup.call(env),
    )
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
