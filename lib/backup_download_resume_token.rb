# frozen_string_literal: true

class BackupDownloadResumeToken
  MAX_TTL = 6.hours.to_i

  def self.key(user_id, backup_filename)
    filename_digest = Digest::SHA256.hexdigest(backup_filename)
    "backup-download-resume-token:#{user_id}:#{filename_digest}"
  end

  def self.set(user_id, backup_filename, token, ttl:)
    ttl = [ttl.to_i, MAX_TTL].min
    return if ttl <= 0

    Discourse.redis.setex(key(user_id, backup_filename), ttl, token)
  end

  def self.compare(user_id, backup_filename, token)
    return false if token.blank?

    token == Discourse.redis.get(key(user_id, backup_filename))
  end
end
