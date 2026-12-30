# frozen_string_literal: true

# name: discourse-policy
# about: Gives the ability to confirm your users have seen or done something, with optional reminders.
# meta_topic_id: 88557
# version: 0.1.1
# authors: Sam Saffron
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-policy

register_asset "stylesheets/common/discourse-policy.scss"
register_asset "stylesheets/common/discourse-policy-builder.scss"

register_svg_icon "user-check"
register_svg_icon "file-signature"

enabled_site_setting :policy_enabled

module ::DiscoursePolicy
  PLUGIN_NAME = "discourse-policy"
end

require_relative "lib/discourse_policy/engine"

after_initialize do
  require_relative "app/controllers/discourse_policy/policy_controller"
  require_relative "app/models/policy_user"
  require_relative "app/models/post_policy_group"
  require_relative "app/models/post_policy"
  reloadable_patch do
    load "#{__dir__}/jobs/scheduled/check_policy.rb" # rubocop:disable Discourse/Plugins/UseRequireRelative
  end
  require_relative "lib/extensions/post_extension"
  require_relative "lib/extensions/post_serializer_extension"
  require_relative "lib/extensions/user_notifications_extension"
  require_relative "lib/extensions/user_option_extension"
  require_relative "lib/policy_mailer"
  require_relative "lib/policy_markup"
  require_relative "lib/post_policy_sync"
  require_relative "lib/post_validator"

  Discourse::Application.routes.append { mount DiscoursePolicy::Engine, at: "/policy" }

  reloadable_patch do
    Post.prepend DiscoursePolicy::PostExtension
    PostSerializer.prepend DiscoursePolicy::PostSerializerExtension
    UserNotifications.prepend DiscoursePolicy::UserNotificationsExtension
    UserOption.prepend DiscoursePolicy::UserOptionExtension
  end

  register_editable_user_option(:policy_email_frequency)

  UserNotifications.append_view_path(File.expand_path("../app/views", __FILE__))

  deprecate_setting(
    "policy_restrict_to_staff_posts",
    "create_policy_allowed_groups",
    false,
    "3.7.0",
  )

  add_to_serializer(:user_option, :policy_email_frequency) { object.policy_email_frequency }

  register_email_unsubscribe_option("policy_email", :policy_email_frequency)

  topic_view_post_custom_fields_allowlister { [DiscoursePolicy::HAS_POLICY] }

  validate(:post, :validate_policy) do
    return unless raw_changed? || wiki_changed?

    validator = DiscoursePolicy::PostValidator.new(self)
    return unless validator.validate_post

    true
  end

  on(:post_process_cooked) { |doc, post| DiscoursePolicy::PostPolicySync.reconcile(doc:, post:) }

  on(:post_moved) do |new_post, _original_topic_id, old_post|
    next if old_post.blank? || new_post.id == old_post.id
    next if old_post.wiki? || !old_post.supports_policy?

    old_post.post_policy&.copy_to(new_post)
  end

  on(:posts_merged) do |post, merged_posts|
    source =
      merged_posts.find do |merged|
        DiscoursePolicy::PolicyMarkup.rendered_policies(merged.raw).any?
      end
    next if source.blank?

    if source.post_policy && [source, post].all? { |p| !p.wiki? && p.supports_policy? }
      source.post_policy.copy_to(post)
    else
      DiscoursePolicy::PostPolicySync.clear(post)
    end
  end

  add_to_serializer(:current_user, :can_create_policy) do
    object.in_any_groups?(SiteSetting.create_policy_allowed_groups_map)
  end

  add_report("unaccepted-policies") do |report|
    report.modes = [:table]

    report.labels = [
      { property: :topic_id, title: I18n.t("reports.unaccepted-policies.labels.topic_id") },
      { property: :user_id, title: I18n.t("reports.unaccepted-policies.labels.user_id") },
    ]

    results = DB.query(<<~SQL)
      SELECT distinct t.id AS topic_id, gu.user_id AS user_id
      FROM post_policies pp
      JOIN post_policy_groups pg on pg.post_policy_id = pp.id
      JOIN posts p ON p.id = pp.post_id AND p.deleted_at is null AND NOT p.wiki
        AND p.user_id > 0 AND NOT p.via_email AND COALESCE(p.action_code, '') = ''
      JOIN topics t ON t.id = p.topic_id AND t.deleted_at is null
        AND (p.post_number > 1 OR t.subtype IS DISTINCT FROM 'system_message')
      JOIN group_users gu ON gu.group_id = pg.group_id
      LEFT JOIN policy_users pu ON
        pu.user_id = gu.user_id AND
        pu.post_policy_id = pp.id AND
        pu.accepted_at IS NOT NULL AND
        pu.revoked_at IS NULL AND
        (pu.expired_at IS NULL OR pu.expired_at < pu.accepted_at) AND
        ((pu.version IS NULL AND pp.version IS NULL) OR
        (pp.version IS NOT NULL AND pu.version IS NOT NULL AND pu.version = pp.version))
      WHERE pu.id IS NULL
    SQL

    report.data = []
    results.each do |row|
      data = {}
      data[:user_id] = row.user_id
      data[:topic_id] = row.topic_id
      report.data << data
    end
  end
end
