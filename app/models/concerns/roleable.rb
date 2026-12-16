# frozen_string_literal: true

module Roleable
  extend ActiveSupport::Concern

  included do
    scope :admins, -> { where(admin: true) }
    scope :active_admins, -> { real.admins.where(active: true) }
    scope :moderators, -> { where(moderator: true) }
    scope :staff, -> { where("moderator or admin ") }
    scope :whisperers,
          -> do
            group_ids = SiteSetting.whispers_allowed_groups_map
            next none if group_ids.empty?

            members = GroupUser.where(group_id: group_ids).select(:user_id)
            # A UNION keeps each side on its own index; an OR scans the users table.
            where("users.id IN (#{admins.select(:id).to_sql} UNION #{members.to_sql})")
          end
  end

  # any user that is either a moderator or an admin
  def staff?
    admin || moderator
  end

  def regular?
    !staff?
  end

  def whisperer?
    return false if SiteSetting.whispers_allowed_groups_map.empty?
    return true if admin
    return @whisperer unless @whisperer.nil?

    @whisperer = group_users.exists?(group_id: SiteSetting.whispers_allowed_groups_map)
  end

  def category_group_moderator?
    SiteSetting.enable_category_group_moderation &&
      CategoryModerationGroup.where(group_id: group_users.select(:group_id)).exists?
  end

  def grant_moderation!
    return if moderator
    set_permission("moderator", true)
    auto_approve_user
    if human?
      enqueue_staff_welcome_message(:moderator)
      set_default_notification_levels(:moderators)
    end
  end

  def revoke_moderation!
    set_permission("moderator", false)
  end

  def grant_admin!
    return if admin
    set_permission("admin", true)
    auto_approve_user
    if human?
      enqueue_staff_welcome_message(:admin)
      set_default_notification_levels(:admins)
    end
  end

  def revoke_admin!
    set_permission("admin", false)
  end

  def save_and_refresh_staff_groups!
    transaction do
      save!
      Group.refresh_automatic_groups!(:admins, :moderators, :staff)
    end
  end

  def set_permission(permission_name, value)
    public_send("#{permission_name}=", value)
    save_and_refresh_staff_groups!
  end

  def set_default_notification_levels(group_name)
    Group.set_category_and_tag_default_notification_levels!(self, group_name)
    if group_name == :admins || group_name == :moderators
      Group.set_category_and_tag_default_notification_levels!(self, :staff)
    end
  end

  def reload(options = nil)
    @whisperer = nil
    super(options)
  end

  private

  def auto_approve_user
    if reviewable = ReviewableUser.pending.find_by(target: self)
      reviewable.perform(Discourse.system_user, :approve_user, send_email: false)
    else
      ReviewableUser.set_approved_fields!(self, Discourse.system_user)
      save!
    end
  end
end
