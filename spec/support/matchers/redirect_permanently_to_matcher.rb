# frozen_string_literal: true

# A page load answered with a permanent redirect to `target` (a path and query
# string), e.g. a retired admin URL sent to its new page by AdminRedirects.
RSpec::Matchers.define :redirect_permanently_to do |target|
  match do |response|
    location = response.location.to_s.delete_prefix(Discourse.base_url)
    response.status == 301 && location.delete_prefix(Discourse.base_path) == target
  end

  failure_message do |response|
    "expected a 301 to #{target}, got #{response.status} #{response.location}"
  end
end
