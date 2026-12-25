# frozen_string_literal: true

# name: discourse-suggested-edits
# about: Allows users to suggest edits to first posts in configured categories/tags
# meta_topic_id: 398691
# version: 0.1.0
# authors: Discourse
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-suggested-edits

enabled_site_setting :suggested_edits_enabled

register_asset "stylesheets/suggested-edits.scss"

register_svg_icon "pen-to-square"

module ::DiscourseSuggestedEdits
  PLUGIN_NAME = "discourse-suggested-edits"
end

require_relative "lib/discourse_suggested_edits/engine"

after_initialize do
  DiscourseSuggestedEdits::RegisterFilters.register(self)

  add_api_key_scope(
    :discourse_suggested_edits,
    {
      suggest_edits: {
        actions: %w[
          discourse_suggested_edits/suggestions#index
          discourse_suggested_edits/suggestions#show
          discourse_suggested_edits/suggestions#create
          discourse_suggested_edits/suggestions#update
          discourse_suggested_edits/suggestions#destroy
        ],
      },
    },
  )

  reloadable_patch do
    Post.has_many :suggested_edits, dependent: :destroy
    User.has_many :suggested_edits, dependent: :destroy
    Guardian.prepend(DiscourseSuggestedEdits::GuardianExtensions)
    Topic.attr_writer :suggested_edit_count

    TopicList.on_preload do |topics, topic_list|
      next if !SiteSetting.suggested_edits_enabled || topics.blank?
      next if !topic_list.current_user&.guardian&.can_review_suggested_edits_in_topic_list?

      counts = SuggestedEdit.pending_counts_by_topic(topics.map(&:id))
      topics.each { |topic| topic.suggested_edit_count = counts[topic.id] }
    end
  end

  add_to_class(:topic, :suggested_edit_count) do
    @suggested_edit_count ||= SuggestedEdit.pending_counts_by_topic([id])[id]
  end

  add_to_class(:topic_view, :suggested_edits_summary) do
    @suggested_edits_summary ||= DiscourseSuggestedEdits::TopicSummary.new(self)
  end

  add_to_serializer(
    :post,
    :can_suggest_edit,
    include_condition: -> { object.post_number == 1 && scope.authenticated? },
  ) { scope.can_suggest_edit?(object) }

  add_to_serializer(
    :topic_view,
    :suggested_edits_message_bus_last_id,
    include_condition: -> { object.suggested_edits_summary.available? },
  ) { object.suggested_edits_summary.message_bus_last_id }

  add_to_serializer(
    :topic_view,
    :pending_suggested_edit_count,
    include_condition: -> { !object.suggested_edits_summary.pending_count.nil? },
  ) { object.suggested_edits_summary.pending_count }

  add_to_serializer(
    :topic_view,
    :own_pending_suggested_edit_id,
    include_condition: -> { object.suggested_edits_summary.available? },
  ) { object.suggested_edits_summary.own_pending_id }

  add_to_serializer(:current_user, :can_review_suggested_edits) do
    scope.can_review_suggested_edits_in_topic_list?
  end

  add_to_serializer(
    :topic_list_item,
    :suggested_edit_count,
    include_condition: -> { scope.can_review_suggested_edits_in_topic_list? },
  ) { object.suggested_edit_count }

  on(:post_edited) do |post, _, revisor|
    next unless post.post_number == 1
    next if revisor&.opts&.dig(:suggested_edit)

    DiscourseSuggestedEdits::Action::MarkOutdatedAsStale.call(post: post)
  end

  # Not `on`, which is skipped while the plugin is disabled: suggestions made
  # before then would be destroyed with the source user.
  # rubocop:disable Discourse/Plugins/UsePluginInstanceOn
  DiscourseEvent.on(:merging_users) do |source_user, target_user|
    DiscourseSuggestedEdits::UserMerger.merge(source_user, target_user)
  end
  # rubocop:enable Discourse/Plugins/UsePluginInstanceOn
end
