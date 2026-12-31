# frozen_string_literal: true

module Jobs
  class RefreshUnreadCheckpoint < ::Jobs::Base
    def self.enqueue(user_id)
      key = "refresh_unread_checkpoint:#{user_id}"
      return unless Discourse.redis.set(key, 1, nx: true, ex: 10.minutes.to_i)
      return if Discourse.readonly_mode?

      # The post-deploy migration runs once the last legacy writer has stopped.
      if DB.query_single("SELECT 1 FROM schema_migrations WHERE version = '20261230081144'").none?
        return
      end

      Jobs.enqueue(:refresh_unread_checkpoint, user_id:)
    rescue Redis::BaseError, RedisClient::Error, ConnectionPool::TimeoutError => e
      Discourse.warn_exception(e, message: "Could not enqueue unread checkpoint refresh")
    end

    def execute(args)
      return if Discourse.readonly_mode?

      user_id = args.fetch(:user_id)
      return unless UserStat.find_by(user_id:)&.unread_checkpoint_due?

      UserStat.refresh_unread_checkpoint(user_id)
    end
  end
end
