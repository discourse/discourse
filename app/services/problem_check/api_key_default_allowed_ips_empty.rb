# frozen_string_literal: true

# An empty (or unparseable) site-wide default makes every key that includes
# "default" reject requests from any address outside its own list, which is
# easy to cause by clearing the setting.
class ProblemCheck::ApiKeyDefaultAllowedIpsEmpty < ProblemCheck
  self.priority = "high"

  def call
    return no_problem if ApiKey.default_allowed_ips.present?

    counts = ApiKey.default_ip_key_counts
    return no_problem if counts[:total].zero?

    key =
      if counts[:visible].zero?
        "dashboard.problem.api_key_default_allowed_ips_empty_hidden"
      elsif counts[:visible] < counts[:total]
        "dashboard.problem.api_key_default_allowed_ips_empty_mixed"
      end
    problem(override_key: key, override_data: { count: counts[:total] })
  end
end
