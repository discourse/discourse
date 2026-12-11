# frozen_string_literal: true

class UserProfileReadQuery
  DEFAULT_POST_LIMIT = 30
  MAX_POST_LIMIT = 50
  MAX_USERNAME_LENGTH = 60
  MAX_OFFSET = 9_223_372_036_854_775_807
  ACTIVITY_TYPES = {
    "likes" => :like,
    "was_liked" => :was_liked,
    "topics" => :new_topic,
    "replies" => :reply,
    "responses" => :response,
    "mentions" => :mention,
    "quotes" => :quote,
    "edits" => :edit,
    "private_messages_sent" => :new_private_message,
    "private_messages_received" => :got_private_message,
    "solved" => :solved,
    "assigned" => :assigned,
    "linked" => :linked,
  }.freeze
  ACTIVITY_NAMES = ACTIVITY_TYPES.invert.freeze

  Page = Data.define(:actions, :has_more)

  def self.activity_name(action_type)
    ACTIVITY_NAMES.fetch(UserAction.types[action_type], "unknown")
  end

  def self.find(username:, guardian:)
    return unless username.is_a?(String) && username.length.between?(1, MAX_USERNAME_LENGTH)
    return if guardian.anonymous? && SiteSetting.login_required

    user = User.find_by_username(username)
    return unless user

    can_see_inactive =
      guardian.is_staff? || guardian.is_me?(user) ||
        (guardian.authenticated? && SiteSetting.show_inactive_accounts)
    return unless user.active? || can_see_inactive

    user if guardian.can_see_profile?(user)
  end

  def self.posts(username:, guardian:, page: 0, limit: DEFAULT_POST_LIMIT)
    post_actions = [UserAction::NEW_TOPIC, UserAction::REPLY]
    user = find(username:, guardian:)
    return unless user && guardian.can_see_user_actions?(user, post_actions)

    page = Discourse::Utils.exact_integer(page)
    limit = Discourse::Utils.exact_integer(limit)
    if !page || page.negative? || !limit&.between?(1, MAX_POST_LIMIT) || page * limit > MAX_OFFSET
      raise Discourse::InvalidParameters
    end

    actions =
      UserAction.stream(
        user_id: user.id,
        user:,
        offset: page * limit,
        limit: limit + 1,
        action_types: post_actions,
        guardian:,
        ignore_private_messages: true,
      ).to_a
    Page.new(actions: actions.first(limit), has_more: actions.length > limit)
  end

  def self.actions(
    username:,
    guardian:,
    action_types: nil,
    acting_username: nil,
    offset: 0,
    limit: DEFAULT_POST_LIMIT,
    include_private_messages: false,
    requester_only: false
  )
    user = find(username:, guardian:)
    return unless user

    if !action_types.nil? &&
         !(
           action_types.is_a?(Array) && action_types.present? &&
             action_types.uniq.size == action_types.size &&
             action_types.all? { |name| ACTIVITY_TYPES.key?(name) }
         )
      raise Discourse::InvalidParameters
    end
    if !acting_username.nil? &&
         !(acting_username.is_a?(String) && acting_username.length.between?(1, MAX_USERNAME_LENGTH))
      raise Discourse::InvalidParameters
    end
    offset = Discourse::Utils.exact_integer(offset)
    limit = Discourse::Utils.exact_integer(limit)
    unless offset&.between?(0, MAX_OFFSET) && limit&.between?(1, 100)
      raise Discourse::InvalidParameters
    end

    types = Array(action_types).map { |name| UserAction.types.fetch(ACTIVITY_TYPES.fetch(name)) }
    return unless guardian.can_see_user_actions?(user, types)
    private_types = UserAction.private_types
    can_read_private_activity =
      (!requester_only || guardian.is_me?(user)) &&
        guardian.can_see_user_actions?(user, private_types)
    if types.empty?
      types = UserAction.types.values_at(*ACTIVITY_TYPES.values) if requester_only
      types =
        (types.presence || UserAction.types.values) - private_types unless can_read_private_activity
    elsif !can_read_private_activity && (types & private_types).present?
      return
    end

    include_private_messages &&= action_types.present? && (!requester_only || guardian.is_me?(user))
    rows =
      UserAction.stream(
        user_id: user.id,
        user:,
        offset:,
        limit: limit + 1,
        action_types: types,
        guardian:,
        ignore_private_messages: !include_private_messages,
        require_private_message_membership: requester_only,
        acting_username:,
      ).to_a
    Page.new(actions: rows.first(limit), has_more: rows.length > limit)
  end
end
