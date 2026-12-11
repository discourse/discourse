# frozen_string_literal: true

class PrivateMessageReadQuery
  MAILBOXES = %w[inbox sent archive unread new].freeze
  MAX_OFFSET = 9_223_372_036_854_775_807
  GroupNotFound = Class.new(StandardError)
  SentGroupMailbox = Class.new(StandardError)
  MessageNotFound = Class.new(StandardError)
  MailboxAccessDenied = Class.new(Discourse::InvalidAccess)
  Inbox = Data.define(:target, :group, :topics, :topic_users, :archived, :has_more)
  Page = Data.define(:topic, :posts, :topic_user, :message_archived, :has_more)

  def initialize(guardian:, requester_only: false)
    @guardian = guardian
    @requester_only = requester_only
  end

  def list(username: nil, mailbox: "inbox", group_name: nil, page: 0, per_page: 30)
    raise Discourse::InvalidAccess unless @guardian.authenticated?
    page = Discourse::Utils.exact_integer(page)
    per_page = Discourse::Utils.exact_integer(per_page)
    if MAILBOXES.exclude?(mailbox) || !page || page.negative? || !per_page&.between?(1, 100) ||
         (page + 1) * per_page > MAX_OFFSET
      raise Discourse::InvalidParameters
    end
    target = username ? User.find_by_username(username) : @guardian.user
    raise MailboxAccessDenied unless target && @guardian.can_see_private_messages?(target.id)
    if (%w[new unread].include?(mailbox) || @requester_only) && target != @guardian.user
      raise MailboxAccessDenied
    end

    group = find_group(group_name, mailbox)
    topics = message_list(target, mailbox, group, page, per_page).topics
    has_more = message_list(target, mailbox, group, (page + 1) * per_page, 1).topics.present?
    user_lookup = UserLookup.new(topics.flat_map(&:allowed_user_ids))
    topics.each do |topic|
      topic.participants = topic.participants_summary(user: target, user_lookup:)
    end
    topic_users =
      TopicUser.where(user_id: target.id, topic_id: topics.map(&:id)).index_by(&:topic_id)
    Inbox.new(
      target:,
      group:,
      topics:,
      topic_users:,
      archived: archive_state(topics, target),
      has_more:,
    )
  end

  def find(topic_id:)
    raise Discourse::InvalidAccess unless @guardian.authenticated?
    topic_id = Discourse::Utils.exact_integer(topic_id)
    raise Discourse::InvalidParameters unless topic_id&.positive?

    topic = Topic.private_messages.includes(:allowed_users, :allowed_groups).find_by(id: topic_id)
    raise MessageNotFound unless topic && @guardian.can_see?(topic)
    ensure_requester_membership!(topic)

    topic
  end

  def read(topic_id:, start_post_number: 1, post_limit: 5)
    raise Discourse::InvalidAccess unless @guardian.authenticated?

    start_post_number = Discourse::Utils.exact_integer(start_post_number)
    post_limit = Discourse::Utils.exact_integer(post_limit)
    unless start_post_number&.positive? && post_limit&.between?(1, 50)
      raise Discourse::InvalidParameters
    end

    topic_id = Discourse::Utils.exact_integer(topic_id)
    raise Discourse::InvalidParameters unless topic_id&.positive?

    result =
      TopicReadQuery.call(
        topic_id:,
        guardian: @guardian,
        start_post_number:,
        limit: post_limit,
      ) do |topic|
        raise MessageNotFound unless topic.private_message?
        ensure_requester_membership!(topic)
      end
    raise MessageNotFound unless result

    topic = result.topic
    Page.new(
      topic:,
      posts: result.posts,
      topic_user: TopicUser.find_by(topic:, user: @guardian.user),
      message_archived: topic.message_archived?(@guardian.user),
      has_more: result.has_more,
    )
  end

  private

  def ensure_requester_membership!(topic)
    if @requester_only && !Topic.private_messages_for_user(@guardian.user).exists?(id: topic.id)
      raise MessageNotFound
    end
  end

  def find_group(group_name, mailbox)
    return if group_name.nil?
    unless group_name.is_a?(String) && group_name.length.between?(1, 100)
      raise Discourse::InvalidParameters
    end
    if group_name.blank?
      raise Discourse::InvalidParameters if @requester_only
      return
    end
    raise SentGroupMailbox if mailbox == "sent"

    group = Group.find_by("LOWER(groups.name) = ?", group_name.downcase)
    raise GroupNotFound unless group
    if @guardian.can_see_group_messages?(group)
      raise GroupNotFound if @requester_only && !group.users.exists?(id: @guardian.user.id)

      return group
    end
    if @requester_only || !Group.visible_groups(@guardian.user).exists?(id: group.id)
      raise GroupNotFound
    end
    raise MailboxAccessDenied
  end

  def message_list(target, mailbox, group, page, per_page)
    query = TopicQuery.new(target, page:, per_page:, group_name: group&.name, guardian: @guardian)
    method_name = "list_private_messages"
    method_name += "_group" if group
    method_name += "_#{mailbox}" if mailbox != "inbox"
    query.public_send(method_name, target)
  end

  def archive_state(topics, target)
    topic_ids = topics.map(&:id)
    user_archived_ids =
      UserArchivedMessage.where(user_id: target.id, topic_id: topic_ids).pluck(:topic_id).to_set
    group_ids = topics.flat_map(&:allowed_group_ids).uniq
    member_group_ids = GroupUser.where(user_id: target.id, group_id: group_ids).pluck(:group_id)
    archived_pairs =
      GroupArchivedMessage
        .where(topic_id: topic_ids, group_id: member_group_ids)
        .pluck(:topic_id, :group_id)
        .to_set

    topics.to_h do |topic|
      topic_group_ids = topic.allowed_group_ids & member_group_ids
      all_groups_archived =
        topic_group_ids.present? &&
          topic_group_ids.all? { |group_id| archived_pairs.include?([topic.id, group_id]) }
      [topic.id, user_archived_ids.include?(topic.id) || all_groups_archived]
    end
  end
end
