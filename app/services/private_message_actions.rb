# frozen_string_literal: true

class PrivateMessageActions
  class Error < StandardError
    attr_reader :translation_key, :details

    def initialize(translation_key, **details)
      @translation_key = translation_key
      @details = details
      super(translation_key)
    end
  end

  Invitation = Data.define(:type, :recipient, :notifications_requested)

  def self.create!(
    guardian:,
    title:,
    raw:,
    usernames: [],
    user_ids: [],
    group_names: [],
    group_ids: [],
    email_addresses: []
  )
    actor = guardian.user or raise Discourse::InvalidAccess
    recipients = [usernames, group_names, email_addresses]
    valid_recipients =
      recipients.all? do |list|
        list.is_a?(Array) &&
          list.all? { |recipient| recipient.is_a?(String) && !recipient.include?(",") }
      end
    id_lists = [user_ids, group_ids]
    valid_recipient_ids = id_lists.all? { |list| list.is_a?(Array) && list.all?(Integer) }
    if !valid_recipients || !valid_recipient_ids || (user_ids.present? && usernames.present?) ||
         (group_ids.present? && group_names.present?)
      raise Error.new("mcp.errors.private_message_invalid_recipient")
    end

    if recipients.all?(&:empty?) && id_lists.all?(&:empty?)
      raise Error.new("mcp.errors.private_message_recipient_required")
    end

    limit = SiteSetting.max_allowed_message_recipients
    recipient_count =
      id_lists.sum { |list| list.uniq.length } +
        recipients.sum { |list| list.uniq(&:downcase).length }
    if !actor.staff? && recipient_count > limit
      raise Error.new("max_pm_recipients", recipients_limit: limit)
    end

    options = { title:, raw:, archetype: Archetype.private_message }
    options[:target_usernames] = usernames.uniq(&:downcase).join(",") if usernames.present?
    options[:target_user_ids] = user_ids.uniq if user_ids.present?
    options[:target_group_names] = group_names.uniq(&:downcase).join(",") if group_names.present?
    options[:target_group_ids] = group_ids.uniq if group_ids.present?
    options[:target_emails] = email_addresses.uniq.join(",") if email_addresses.present?
    PostCreator.create!(actor, options)
  end

  def self.reply!(guardian:, topic:, raw:, reply_to_post_number: nil, requester_only: false)
    ensure_message_access!(guardian, topic, requester_only:)

    PostCreator.create!(
      guardian.user,
      topic_id: topic.id,
      raw:,
      reply_to_post_number:,
      skip_staff_author_pm_membership_sync: requester_only,
    ) do
      parent =
        Post.lock.find_by(
          topic_id: topic.id,
          post_number: reply_to_post_number,
        ) if reply_to_post_number
      current_topic = Topic.lock.find_by(id: topic.id)
      ensure_message_access!(guardian, current_topic, requester_only:)
      guardian.ensure_can_create!(Post, current_topic)
      yield parent, current_topic if block_given?
    end
  end

  def self.invite!(
    guardian:,
    topic:,
    username: nil,
    user_id: nil,
    group_name: nil,
    group_id: nil,
    email_address: nil,
    notify_group_members: nil,
    custom_message: nil,
    requester_only: false
  )
    ensure_message_access!(guardian, topic, requester_only:)
    if [username, user_id, group_name, group_id, email_address].compact_blank.length != 1
      raise Error.new("mcp.errors.private_message_single_recipient")
    end
    group_selected = group_name.present? || group_id.present?
    if !notify_group_members.nil? && !group_selected
      raise Error.new("mcp.errors.private_message_group_notification")
    end
    if custom_message.present? && email_address.blank?
      raise Error.new("mcp.errors.private_message_email_message")
    end

    PostCreator.with_topic_lock(topic.id) do
      topic.reload
      ensure_message_access!(guardian, topic, requester_only:)

      if !guardian.is_staff? && topic.reached_recipients_limit?
        raise Error.new(
                "pm_reached_recipients_limit",
                recipients_limit: SiteSetting.max_allowed_message_recipients,
              )
      end

      if group_selected
        group = group_id ? Group.find_by(id: group_id) : Group.find_by(name: group_name)
        invite_group!(topic, guardian, group, notify_group_members != false)
      elsif username.present? || user_id
        user = user_id ? User.find_by(id: user_id) : User.find_by_username(username)
        invite_user!(topic, guardian, user)
      else
        invite_email!(topic, guardian, email_address, custom_message)
      end
    end
  end

  def self.ensure_message_access!(guardian, topic, requester_only:)
    raise Discourse::InvalidAccess unless guardian.authenticated?

    guardian.ensure_can_see!(topic)
    raise Discourse::InvalidParameters unless topic.private_message?

    if requester_only && !Topic.private_messages_for_user(guardian.user).exists?(id: topic.id)
      raise PrivateMessageReadQuery::MessageNotFound
    end
  end
  private_class_method :ensure_message_access!

  def self.invite_group!(topic, guardian, group, notifications_requested)
    raise Error.new("mcp.errors.group_not_found") unless group && guardian.can_see_group?(group)

    guardian.ensure_can_invite_group_to_private_message!(group, topic)
    if topic.topic_allowed_groups.exists?(group_id: group.id)
      raise Error.new("mcp.errors.private_message_invite_failed")
    end

    topic.invite_group(guardian.user, group, should_notify: notifications_requested)
    Invitation.new(type: :group, recipient: group, notifications_requested:)
  end
  private_class_method :invite_group!

  def self.invite_user!(topic, guardian, user)
    raise Error.new("mcp.errors.user_not_found") unless user

    guardian.ensure_can_invite_to!(topic)
    unless topic.invite(guardian.user, user)
      raise Error.new("mcp.errors.private_message_invite_failed")
    end
    Invitation.new(type: :user, recipient: user, notifications_requested: nil)
  end
  private_class_method :invite_user!

  def self.invite_email!(topic, guardian, email_address, custom_message)
    guardian.ensure_can_invite_via_email!(topic)
    begin
      unless topic.invite(guardian.user, email_address, nil, custom_message)
        raise Error.new("mcp.errors.private_message_invite_failed")
      end
    rescue Topic::UserExists, Topic::NotAllowed, Invite::UserExists
      # revealing the rejection could identify the account behind an address
    end
    Invitation.new(type: :email, recipient: nil, notifications_requested: nil)
  end
  private_class_method :invite_email!
end
