# frozen_string_literal: true

if defined?(FastFabricator)
  FastFabricator.allow_plugin("discourse-topic-voting", kinds: %i[category])
  FastFabricator.register_dirty_model(DiscourseTopicVoting::CategorySetting, kinds: %i[category])
end
