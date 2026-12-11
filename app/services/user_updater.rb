# frozen_string_literal: true

class UserUpdater
  SELF_SERVICE_PROFILE_FIELDS = %i[
    name
    bio_raw
    location
    website
    title
    date_of_birth
    locale
    profile_background_upload_url
    card_background_upload_url
  ].freeze
  OwnProfileUpdate = Data.define(:user, :fields, :avatar_updated)

  class OwnProfileUpdateFailed < StandardError
    attr_reader :code

    def initialize(code = nil, message: nil)
      @code = code
      super(message)
    end
  end

  LEGACY_SHOW_ORIGINAL_CONTENT_ATTR = :show_original_content
  TIMESTAMP_COLUMNS = %w[created_at updated_at].freeze

  CATEGORY_IDS = {
    watched_first_post_category_ids: :watching_first_post,
    watched_category_ids: :watching,
    tracked_category_ids: :tracking,
    regular_category_ids: :regular,
    muted_category_ids: :muted,
  }

  TAG_NAMES = {
    watching_first_post_tags: :watching_first_post,
    watched_tags: :watching,
    tracked_tags: :tracking,
    muted_tags: :muted,
  }

  OPTION_ATTR = %i[
    mailing_list_mode
    mailing_list_mode_frequency
    email_digests
    email_level
    email_messages_level
    external_links_in_new_tab
    enable_quoting
    enable_smart_lists
    enable_markdown_monospace_font
    color_scheme_id
    dark_scheme_id
    interface_color_mode
    dynamic_favicon
    automatically_unpin_topics
    digest_after_minutes
    new_topic_duration_minutes
    auto_track_topics_after_msecs
    notification_level_when_replying
    email_previous_replies
    email_in_reply_to
    like_notification_frequency
    notify_on_linked_posts
    push_notification_level
    enable_upcoming_change_available_notifications
    include_tl0_in_digests
    theme_ids
    allow_private_messages
    enable_allowed_pm_users
    homepage_id
    hide_profile
    hide_presence
    text_size
    title_count_mode
    timezone
    skip_new_user_tips
    seen_popups
    default_calendar
    bookmark_auto_delete_preference
    sidebar_link_to_filtered_list
    sidebar_show_count_of_new_items
    watched_precedence_over_muted
    composition_mode
    send_shortcut
    automatically_translate
    understood_languages
    hidden_composer_toolbar_buttons
  ]

  NOTIFICATION_SCHEDULE_ATTRS = -> do
    attrs = [:enabled]
    7.times do |n|
      attrs.push(:"day_#{n}_start_time")
      attrs.push(:"day_#{n}_end_time")
    end
    { user_notification_schedule: attrs }
  end.call

  def self.update_own_profile!(guardian:, username:, attributes:, upload_id: nil)
    user = User.find_by_username(username)
    raise Discourse::InvalidAccess unless user && guardian.user == user

    attributes = attributes.slice(*SELF_SERVICE_PROFILE_FIELDS)
    user.with_lock do
      upload = own_avatar_upload(upload_id, user, guardian)
      raise OwnProfileUpdateFailed.new(:user_update_required) if attributes.empty? && upload.blank?
      ensure_owned_backgrounds!(attributes, user, guardian)

      unless new(guardian.user, user).update(attributes)
        raise OwnProfileUpdateFailed.new(message: user.errors.full_messages.join(", "))
      end
      UserAvatarUpdater.update(guardian, user, upload) if upload
      OwnProfileUpdate.new(
        user: user.reload,
        fields: attributes.keys.map(&:to_s) + (upload ? ["upload_id"] : []),
        avatar_updated: upload.present?,
      )
    end
  end

  def self.own_avatar_upload(upload_id, user, guardian)
    return if upload_id.blank?

    guardian.ensure_can_pick_avatar_source!(user, "custom")
    owned_profile_upload!(Upload.find_by(id: upload_id), user)
  end
  private_class_method :own_avatar_upload

  def self.ensure_owned_backgrounds!(attributes, user, guardian)
    if attributes.key?(:profile_background_upload_url) &&
         attributes[:profile_background_upload_url] != ""
      guardian.ensure_can_upload_profile_header!(user)
      owned_profile_upload!(Upload.get_from_url(attributes[:profile_background_upload_url]), user)
    end
    if attributes.key?(:card_background_upload_url) && attributes[:card_background_upload_url] != ""
      guardian.ensure_can_upload_user_card_background!(user)
      owned_profile_upload!(Upload.get_from_url(attributes[:card_background_upload_url]), user)
    end
  end
  private_class_method :ensure_owned_backgrounds!

  def self.owned_profile_upload!(upload, user)
    owned =
      upload &&
        (
          upload.user_id == user.id ||
            (!upload.secure? && upload.user_uploads.exists?(user_id: user.id))
        )
    raise OwnProfileUpdateFailed.new(:upload_not_found) unless owned
    upload
  end
  private_class_method :owned_profile_upload!

  def initialize(actor, user)
    @user = user
    @user_guardian = Guardian.new(user)
    @guardian = Guardian.new(actor)
    @actor = actor
  end

  def update(attributes = {})
    if attributes.key?(LEGACY_SHOW_ORIGINAL_CONTENT_ATTR)
      attributes[:automatically_translate] = attributes[LEGACY_SHOW_ORIGINAL_CONTENT_ATTR].to_s !=
        "true" unless attributes.key?(:automatically_translate)
      attributes.delete(LEGACY_SHOW_ORIGINAL_CONTENT_ATTR)
    end

    user_profile = user.user_profile
    user_profile.dismissed_banner_key = attributes[:dismissed_banner_key] if attributes[
      :dismissed_banner_key
    ].present?
    unless SiteSetting.enable_discourse_connect && SiteSetting.discourse_connect_overrides_bio
      user_profile.bio_raw = attributes.fetch(:bio_raw) { user_profile.bio_raw }
    end

    unless SiteSetting.enable_discourse_connect && SiteSetting.discourse_connect_overrides_location
      user_profile.location = attributes.fetch(:location) { user_profile.location }
    end

    unless SiteSetting.enable_discourse_connect && SiteSetting.discourse_connect_overrides_website
      user_profile.website = format_url(attributes.fetch(:website) { user_profile.website })
    end

    if attributes.key?(:profile_background_upload_url)
      if attributes[:profile_background_upload_url] == "" ||
           !guardian.can_upload_profile_header?(user)
        user_profile.profile_background_upload_id = nil
      elsif upload = Upload.get_from_url(attributes[:profile_background_upload_url])
        user_profile.profile_background_upload_id = upload.id
      end
    end

    if attributes.key?(:card_background_upload_url)
      if attributes[:card_background_upload_url] == "" ||
           !guardian.can_upload_user_card_background?(user)
        user_profile.card_background_upload_id = nil
      elsif upload = Upload.get_from_url(attributes[:card_background_upload_url])
        user_profile.card_background_upload_id = upload.id
      end
    end

    if attributes[:user_notification_schedule]
      user_notification_schedule =
        user.user_notification_schedule || UserNotificationSchedule.new(user: user)
      user_notification_schedule.assign_attributes(attributes[:user_notification_schedule])
    end

    old_user_name = user.name.presence || ""

    user.name = attributes.fetch(:name) { user.name } if guardian.can_edit_name?(user)

    user.locale = attributes.fetch(:locale) { user.locale }
    if user.will_save_change_to_locale? && !user.locale_allowed?
      user.errors.add(:locale, :invalid)
      return false
    end
    user.date_of_birth = attributes.fetch(:date_of_birth) { user.date_of_birth }

    if attributes[:title] && attributes[:title] != user.title &&
         guardian.can_grant_title?(user, attributes[:title])
      user.title = attributes[:title]
    end

    if SiteSetting.user_selected_primary_groups && attributes[:primary_group_id] &&
         attributes[:primary_group_id] != user.primary_group_id &&
         guardian.can_use_primary_group?(user, attributes[:primary_group_id])
      user.primary_group_id = attributes[:primary_group_id]
    elsif SiteSetting.user_selected_primary_groups && attributes[:primary_group_id] &&
          attributes[:primary_group_id].blank?
      user.primary_group_id = nil
    end

    attributes[:homepage_id] = nil if attributes[:homepage_id] == "-1"

    if attributes[:flair_group_id] && attributes[:flair_group_id] != user.flair_group_id &&
         (
           attributes[:flair_group_id].blank? ||
             guardian.can_use_flair_group?(user, attributes[:flair_group_id])
         )
      user.flair_group_id = attributes[:flair_group_id]
    end

    if @guardian.can_change_tracking_preferences?(user)
      CATEGORY_IDS.each do |attribute, level|
        if ids = attributes[attribute]
          CategoryUser.batch_set(user, level, ids)
        end
      end

      TAG_NAMES.each do |attribute, level|
        if attributes.has_key?(attribute)
          TagUser.batch_set(user, level, attributes[attribute]&.split(",") || [])
        end
      end
    end

    save_options = false

    # special handling for theme_id cause we need to bump a sequence number
    if attributes.key?(:theme_ids)
      attributes[:theme_ids].reject!(&:blank?)
      attributes[:theme_ids].map!(&:to_i)

      if @user_guardian.allow_themes?(attributes[:theme_ids])
        user.user_option.theme_key_seq += 1 if user.user_option.theme_ids != attributes[:theme_ids]
      else
        attributes.delete(:theme_ids)
      end
    end

    if attributes.key?(:text_size)
      user.user_option.text_size_seq += 1 if user.user_option.text_size.to_s !=
        attributes[:text_size]
    end

    OPTION_ATTR.each do |attribute|
      if attributes.key?(attribute)
        save_options = true

        if [true, false].include?(user.user_option.public_send(attribute))
          val = attributes[attribute].to_s == "true"
          user.user_option.public_send("#{attribute}=", val)
        else
          user.user_option.public_send("#{attribute}=", attributes[attribute])
        end
      end
    end

    if attributes.key?(:skip_new_user_tips) && user.user_option.skip_new_user_tips
      user.user_option.seen_popups = [-1]
    end

    # automatically disable digests when mailing_list_mode is enabled
    user.user_option.email_digests = false if user.user_option.mailing_list_mode

    fields = attributes[:custom_fields]
    user.custom_fields = user.custom_fields.merge(fields) if fields.present?

    saved = nil

    User.transaction do
      update_muted_users(attributes[:muted_usernames]) if attributes.key?(:muted_usernames)

      if attributes.key?(:allowed_pm_usernames)
        update_allowed_pm_users(attributes[:allowed_pm_usernames])
      end

      if attributes.key?(:discourse_connect)
        update_discourse_connect(attributes[:discourse_connect])
      end

      if attributes.key?(:user_associated_accounts)
        updated_associated_accounts(attributes[:user_associated_accounts])
      end

      if attributes.key?(:sidebar_category_ids)
        SidebarSectionLinksUpdater.update_category_section_links(
          user,
          category_ids:
            Category
              .secured(@user_guardian)
              .where(id: attributes[:sidebar_category_ids])
              .pluck(:id),
        )
      end

      if attributes.key?(:sidebar_tag_names) && SiteSetting.tagging_enabled
        SidebarSectionLinksUpdater.update_tag_section_links(
          user,
          tag_ids:
            Tag.browsable(@user_guardian).where(name: attributes[:sidebar_tag_names]).pluck(:id),
        )
      end

      if SiteSetting.enable_user_status?
        update_user_status(attributes[:status]) if attributes.has_key?(:status)
      end

      name_changed = user.name_changed?
      saved =
        (!save_options || user.user_option.save) &&
          (user_notification_schedule.nil? || user_notification_schedule.save) &&
          user_profile.save && user.save

      if saved && name_changed && old_user_name.casecmp(attributes.fetch(:name)) != 0
        StaffActionLogger.new(@actor).log_name_change(
          user.id,
          old_user_name,
          attributes.fetch(:name) { "" },
        )
      end

      DiscourseEvent.trigger(:within_user_updater_transaction, user, attributes)
    end

    if saved
      if user_notification_schedule
        if user_notification_schedule.enabled
          user_notification_schedule.create_do_not_disturb_timings(delete_existing: true)
        else
          user_notification_schedule.destroy_scheduled_timings
        end
      end
      DiscourseEvent.trigger(:user_updated, user, changed_columns(user, user_profile))

      if attributes[:custom_fields].present? && user.needs_required_fields_check?
        UserHistory.create!(
          action: UserHistory.actions[:filled_in_required_fields],
          acting_user_id: user.id,
        )
      end
    end

    saved
  end

  def changed_columns(user, user_profile)
    (user.saved_changes.keys | user_profile.saved_changes.keys) - TIMESTAMP_COLUMNS
  end

  def update_muted_users(usernames)
    usernames ||= ""
    desired_usernames = usernames.split(",").reject { |username| user.username == username }
    desired_ids = User.where(username: desired_usernames).pluck(:id)
    if desired_ids.empty?
      MutedUser.where(user_id: user.id).destroy_all
    else
      MutedUser.where("user_id = ? AND muted_user_id not in (?)", user.id, desired_ids).destroy_all

      # SQL is easier here than figuring out how to do the same in AR
      DB.exec(<<~SQL, now: Time.now, user_id: user.id, desired_ids: desired_ids)
        INSERT into muted_users(user_id, muted_user_id, created_at, updated_at)
        SELECT :user_id, id, :now, :now
        FROM users
        WHERE id in (:desired_ids)
        ON CONFLICT DO NOTHING
      SQL
    end
  end

  def update_allowed_pm_users(usernames)
    usernames ||= ""
    desired_usernames = usernames.split(",").reject { |username| user.username == username }
    desired_ids = User.where(username: desired_usernames).pluck(:id)

    if desired_ids.empty?
      AllowedPmUser.where(user_id: user.id).destroy_all
    else
      AllowedPmUser.where(
        "user_id = ? AND allowed_pm_user_id not in (?)",
        user.id,
        desired_ids,
      ).destroy_all

      # SQL is easier here than figuring out how to do the same in AR
      DB.exec(<<~SQL, now: Time.zone.now, user_id: user.id, desired_ids: desired_ids)
        INSERT into allowed_pm_users(user_id, allowed_pm_user_id, created_at, updated_at)
        SELECT :user_id, id, :now, :now
        FROM users
        WHERE id in (:desired_ids)
        ON CONFLICT DO NOTHING
      SQL
    end
  end

  def updated_associated_accounts(associations)
    associations.each do |association|
      user_associated_account =
        UserAssociatedAccount.find_or_initialize_by(
          user_id: user.id,
          provider_name: association[:provider_name],
        )
      if association[:provider_uid].present?
        user_associated_account.update!(provider_uid: association[:provider_uid])
      else
        user_associated_account.destroy!
      end
    end
  end

  private

  def update_user_status(status)
    if status.blank?
      @user.clear_status!
    else
      @user.set_status!(status[:description], status[:emoji], status[:ends_at])
    end
  end

  def update_discourse_connect(discourse_connect)
    external_id = discourse_connect[:external_id]
    sso = SingleSignOnRecord.find_or_initialize_by(user_id: user.id)

    if external_id.present?
      sso.update!(
        external_id: discourse_connect[:external_id],
        last_payload: "external_id=#{discourse_connect[:external_id]}",
      )
    else
      sso.destroy!
    end
  end

  attr_reader :user, :guardian

  def format_url(website)
    return nil if website.blank?

    uri = URI.parse(website)
    "#{"http://" if uri.scheme.blank?}#{website}"
  rescue URI::Error
    website
  end
end
