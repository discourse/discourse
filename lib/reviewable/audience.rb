# frozen_string_literal: true

class Reviewable::Audience
  def self.group(category_id)
    MessageBus::ResourceAudience.group("review", category_id || 0)
  end

  def self.groups_for(guardian)
    return [] unless guardian && SiteSetting.enable_category_moderation_acl
    return [] if guardian.is_staff?

    guardian.category_permissions.moderated_ids.map { |id| group(id) }
  end

  def self.address(category_id)
    MessageBus::ResourceAudience.address(
      "review",
      category_id || 0,
      also: [Group::AUTO_GROUPS[:staff]],
    )
  end

  def self.allows?(guardian, category_id, stream, data)
    data = data.with_indifferent_access
    items = Reviewable.viewable_by(guardian.user, guardian:, preload: false)
    items = items.where(category_id: category_id.nonzero?)
    case stream
    when "/reviewable_action"
      items.exists?(id: data[:reviewable_id])
    when "/reviewable_claimed"
      topic = Topic.with_deleted.find_by(id: data[:topic_id])
      guardian.can_review_topic?(topic) && items.exists?(topic_id: topic.id)
    end
  end

  # Each event refreshes just the item that changed. Recipients of one item
  # need not be allowed to see the other items resolved by the same action.
  def self.publish_action(result)
    ids = result.remove_reviewable_ids | result.affected_reviewable_ids
    Reviewable
      .where(id: ids)
      .find_each do |item|
        data = {
          reviewable_id: item.id,
          remove_reviewable_ids: [item.id],
          reviewable_updates: {
            item.id => {
              status: item.status_for_database,
            },
          },
        }
        MessageBus.publish("/reviewable_action", data, address(item.category_id))
      end
  end

  def self.each_acl_reviewer(category_id, items, except: [])
    return unless category_id && SiteSetting.enable_category_moderation_acl

    Category::Permissions
      .moderation_candidates(category_id)
      .where.not(id: except)
      .find_each do |user|
        guardian = user.guardian
        next if guardian.category_permissions.acl_moderation_ids.exclude?(category_id)
        next unless Reviewable.viewable_by(user, guardian:, preload: false).merge(items).exists?

        yield user
      end
  end
end
