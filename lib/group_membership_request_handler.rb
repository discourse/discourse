# frozen_string_literal: true

class GroupMembershipRequestHandler
  RequestNotFound = Class.new(StandardError)

  def self.handle(guardian, group, user, accept:, require_request: false)
    new(guardian, group, user, accept:).handle(require_request:)
  end

  def initialize(guardian, group, user, accept:)
    @guardian = guardian
    @group = group
    @user = user
    @accept = accept
  end

  def handle(require_request: false)
    guardian.ensure_can_edit!(group)
    request_topic = nil

    Group.transaction do
      group.lock! if require_request
      requests = GroupRequest.where(group_id: group.id, user_id: user.id)
      request = requests.lock.first if require_request
      raise RequestNotFound if require_request && !request

      if accept
        request_topic = request ? find_verified_request_topic(request) : find_request_topic
        group.add(user)
        GroupActionLogger.new(guardian.user, group).log_add_user_to_group(user)
      end

      requests.delete_all
    end

    reply_to_request(request_topic) if accept && request_topic
    { accepted: accept }
  end

  private

  attr_reader :guardian, :group, :user, :accept

  def find_verified_request_topic(request)
    matching_topic_ids = TopicCustomField.where(name: "requested_group_id", value: group.id.to_s)
    Topic
      .where(
        id: matching_topic_ids.select(:topic_id),
        archetype: Archetype.private_message,
        user_id: user.id,
      )
      .where("created_at >= ?", request.created_at)
      .order(id: :desc)
      .first
  end

  def find_request_topic
    Topic.find_by(
      title:
        I18n.t(
          "groups.request_membership_pm.title",
          group_name: group.name,
          locale: user.effective_locale,
        ),
      archetype: Archetype.private_message,
      user_id: user.id,
    )
  end

  def reply_to_request(request_topic)
    PostCreator.new(
      guardian.user,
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
    ).create!
  end
end
