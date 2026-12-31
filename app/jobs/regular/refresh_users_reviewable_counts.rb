# frozen_string_literal: true

class Jobs::RefreshUsersReviewableCounts < ::Jobs::Base
  def execute(args)
    group_ids = args[:group_ids]
    return if group_ids.blank?
    native = GroupUser.where(group_id: group_ids).select(:user_id)
    User.human_users.where(id: native).find_each(&:publish_reviewable_counts)
    if args[:topic_id] && (topic = Topic.with_deleted.find_by(id: args[:topic_id]))
      Reviewable::Audience.each_acl_reviewer(
        topic.category_id,
        Reviewable.where(topic_id: topic.id),
        except: native,
        &:publish_reviewable_counts
      )
    end
  end
end
