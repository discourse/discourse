# frozen_string_literal: true

class GroupMembershipRequestHandler
  RequestNotFound = Class.new(StandardError)
  RequestAudienceChanged = Class.new(StandardError)

  def self.handle(guardian, group, user, accept:, require_request: false, expected_request_id: nil)
    new(guardian, group, user, accept:).handle(require_request:, expected_request_id:)
  end

  def initialize(guardian, group, user, accept:)
    @guardian = guardian
    @group = group
    @user = user
    @accept = accept
  end

  def handle(require_request: false, expected_request_id: nil)
    guardian.ensure_can_edit!(group)
    verified_topic = nil
    request_topic = nil

    Group.transaction do
      requests = GroupRequest.where(group_id: group.id, user_id: user.id)
      requests = requests.where(id: expected_request_id) if expected_request_id
      request = requests.lock.first
      raise RequestNotFound if !request && (require_request || expected_request_id)

      if accept && group.bulk_add([user.id]).present?
        verified_topic = find_verified_request_topic(request) if request
        request_topic = verified_topic || (find_request_topic unless require_request)
        GroupActionLogger.new(guardian.user, group).log_add_user_to_group(user)
      end

      request&.delete
    end

    notified = reply_to_request(request_topic, verified: verified_topic.present?) if request_topic
    { accepted: accept, notified: notified == true }
  end

  private

  attr_reader :guardian, :group, :user, :accept

  def find_verified_request_topic(request)
    matching_topic_ids = TopicCustomField.where(name: "requested_group_id", value: group.id.to_s)
    candidates =
      Topic
        .private_messages
        .where(user_id: user.id)
        .where("topics.created_at >= ?", request.created_at)
    candidates.where(id: matching_topic_ids.select(:topic_id)).order(id: :desc).first ||
      find_legacy_request_topic(candidates, request)
  end

  def find_legacy_request_topic(candidates, request)
    return if request.reason.blank?

    marked_topics = TopicCustomField.where(name: "requested_group_id").select(:topic_id)
    with_request_audience(candidates)
      .where(title: request_title)
      .where.not(id: marked_topics)
      .joins(:first_post)
      .where(posts: { raw: TextCleaner.normalize_whitespaces(request.reason).rstrip })
      .order(id: :desc)
      .first
  end

  def find_request_topic
    Topic.find_by(title: request_title, archetype: Archetype.private_message, user_id: user.id)
  end

  def request_title
    I18n.t(
      "groups.request_membership_pm.title",
      group_name: group.name,
      locale: user.effective_locale,
    )
  end

  def reply_to_request(request_topic, verified:)
    author = guardian.user
    unless guardian.can_create?(Post, request_topic)
      return false if !verified

      author = Discourse.system_user
    end

    post =
      PostCreator
        .new(
          author,
          post_type: Post.types[:regular],
          topic_id: request_topic.id,
          raw:
            I18n.t(
              "groups.request_accepted_pm.body",
              group_name: group.name,
              locale: user.effective_locale,
            ),
          reply_to_post_number: 1,
          target_usernames: user.username,
          skip_validations: true,
          skip_staff_author_pm_membership_sync: true,
        )
        .create { ensure_request_audience!(request_topic.id) if verified }
    !!post&.persisted?
  rescue RequestAudienceChanged
    false
  end

  def ensure_request_audience!(topic_id)
    topics = Topic.private_messages.where(id: topic_id, user_id: user.id)
    raise RequestAudienceChanged unless with_request_audience(topics).exists?
  end

  def with_request_audience(topics)
    owners = group.group_users.where(owner: true).select(:user_id)
    requester = TopicAllowedUser.where(user_id: user.id)
    other_users = TopicAllowedUser.where.not(user_id: user.id).where.not(user_id: owners)
    topics
      .where(id: requester.select(:topic_id))
      .where.not(id: other_users.select(:topic_id))
      .where.not(id: TopicAllowedGroup.select(:topic_id))
  end
end
