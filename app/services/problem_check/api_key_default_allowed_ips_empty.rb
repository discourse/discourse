# frozen_string_literal: true

# An empty (or unparseable) site-wide default makes every key that includes
# "default" reject requests from any address outside its own list, which is
# easy to cause by clearing the setting.
class ProblemCheck::ApiKeyDefaultAllowedIpsEmpty < ProblemCheck
  self.priority = "high"

  def call
    return no_problem if ApiKey.default_allowed_ips.present?
    return no_problem if affected_key_count == 0

    problem
  end

  private

  def affected_key_count
    @affected_key_count ||= ApiKey.active.where(allowed_ips_include_default: true).count
  end

  def translation_data
    { count: affected_key_count }
  end
end
