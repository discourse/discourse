# frozen_string_literal: true

class UserOptionSerializer < ApplicationSerializer
  attributes :user_id,
             :mailing_list_mode,
             :mailing_list_mode_frequency,
             :email_digests,
             :email_level,
             :email_messages_level,
             :external_links_in_new_tab,
             :color_scheme_id,
             :dark_scheme_id,
             :dynamic_favicon,
             :enable_quoting,
             :enable_smart_lists,
             :enable_markdown_monospace_font,
             :digest_after_minutes,
             :automatically_unpin_topics,
             :auto_track_topics_after_msecs,
             :notification_level_when_replying,
             :new_topic_duration_minutes,
             :email_previous_replies,
             :email_in_reply_to,
             :plugin_email_options,
             :like_notification_frequency,
             :notify_on_linked_posts,
             :push_notification_level,
             :enable_upcoming_change_available_notifications,
             :include_tl0_in_digests,
             :theme_ids,
             :theme_key_seq,
             :allow_private_messages,
             :enable_allowed_pm_users,
             :homepage_id,
             :hide_profile_and_presence,
             :hide_profile,
             :hide_presence,
             :text_size,
             :text_size_seq,
             :title_count_mode,
             :bookmark_auto_delete_preference,
             :timezone,
             :skip_new_user_tips,
             :default_calendar,
             :oldest_search_log_date,
             :seen_popups,
             :sidebar_link_to_filtered_list,
             :sidebar_show_count_of_new_items,
             :watched_precedence_over_muted,
             :composition_mode,
             :interface_color_mode,
             :show_original_content,
             :send_shortcut,
             :automatically_translate,
             :understood_languages,
             :hidden_composer_toolbar_buttons

  def digest_after_minutes
    object.digest_after_minutes || SiteSetting.default_email_digest_frequency
  end

  def auto_track_topics_after_msecs
    object.auto_track_topics_after_msecs || SiteSetting.default_other_auto_track_topics_after_msecs
  end

  def notification_level_when_replying
    object.notification_level_when_replying ||
      SiteSetting.default_other_notification_level_when_replying
  end

  def new_topic_duration_minutes
    object.new_topic_duration_minutes || SiteSetting.default_other_new_topic_duration_minutes
  end

  def theme_ids
    object.theme_ids.presence || [SiteSetting.default_theme_id]
  end

  def show_original_content
    !object.automatically_translate
  end
end
