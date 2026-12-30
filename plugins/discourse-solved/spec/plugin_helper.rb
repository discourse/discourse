# frozen_string_literal: true

RSpec.configure do |config|
  # The database rolls back between examples, but the process-level cache does not.
  config.before { DiscourseSolved::AcceptedAnswerCache.clear_local_cache! }
end

FastFabricator.allow_plugin("discourse-solved", kinds: %i[category]) if defined?(FastFabricator)
