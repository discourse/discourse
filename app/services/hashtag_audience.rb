# frozen_string_literal: true

class HashtagAudience
  MAX_GROUP_SETS = 30

  attr_reader :group_id_sets

  def initialize(anonymous:, group_id_sets: [])
    @anonymous = anonymous
    @group_id_sets = group_id_sets.freeze
  end

  def anonymous?
    @anonymous
  end

  def unrestricted?
    !@anonymous && @group_id_sets.empty?
  end

  class << self
    def anonymous
      new(anonymous: true)
    end

    def unrestricted
      new(anonymous: false, group_id_sets: [])
    end

    def public_audience
      if SiteSetting.login_required?
        from_group_sets([expand_group(Group::AUTO_GROUPS[:trust_level_0])])
      else
        anonymous
      end
    end

    def from_group_sets(sets)
      normalized = sets.compact.map { |set| set.uniq.sort }.uniq
      if normalized.size > MAX_GROUP_SETS
        return(
          new(anonymous: false, group_id_sets: [expand_group(Group::AUTO_GROUPS[:trust_level_0])])
        )
      end

      new(anonymous: false, group_id_sets: normalized)
    end

    def expand_group(group_id)
      case group_id
      when Group::AUTO_GROUPS[:admins]
        if SiteSetting.suppress_secured_categories_from_admin
          [
            Group::AUTO_GROUPS[:admins],
            Group::AUTO_GROUPS[:staff],
            Group::AUTO_GROUPS[:trust_level_0],
          ]
        end
      when Group::AUTO_GROUPS[:staff], Group::AUTO_GROUPS[:moderators]
        [
          Group::AUTO_GROUPS[:moderators],
          Group::AUTO_GROUPS[:staff],
          Group::AUTO_GROUPS[:trust_level_0],
        ]
      when *Group.trust_group_ids
        Group.desired_trust_level_groups(group_id - Group::AUTO_GROUPS[:trust_level_0])
      when Group::AUTO_GROUPS[:everyone], Group::AUTO_GROUPS[:logged_in_users]
        [Group::AUTO_GROUPS[:trust_level_0]]
      when Group::AUTO_GROUPS[:anonymous_users]
        nil
      else
        [group_id, Group::AUTO_GROUPS[:trust_level_0]]
      end
    end

    def group_set_matches?(group_ids:, allowed_group_ids:)
      return false if allowed_group_ids.blank?

      everyone_shortcut =
        allowed_group_ids.include?(Group::AUTO_GROUPS[:everyone]) &&
          !SiteSetting.granular_anonymous_and_logged_in_groups_permissions

      if everyone_shortcut || allowed_group_ids.include?(Group::AUTO_GROUPS[:logged_in_users])
        return true
      end

      group_ids.intersect?(allowed_group_ids)
    end

    def for_category(category)
      return public_audience if category.nil? || !category.read_restricted?

      group_ids = CategoryGroup.where(category_id: category.id).distinct.pluck(:group_id)
      return unrestricted if group_ids.empty?

      if !SiteSetting.login_required? &&
           (
             group_ids.include?(Group::AUTO_GROUPS[:everyone]) ||
               group_ids.include?(Group::AUTO_GROUPS[:anonymous_users])
           )
        return anonymous
      end

      from_group_sets(group_ids.filter_map { |gid| expand_group(gid) })
    end

    def for_topic(topic)
      return public_audience if topic.nil?
      return for_category(topic.category) if !topic.private_message?

      user_ids = topic.topic_allowed_users.pluck(:user_id)
      group_ids = topic.topic_allowed_groups.pluck(:group_id)
      group_ids << Group::AUTO_GROUPS[:moderators] if topic.has_flags? || topic.is_official_warning?
      return public_audience if user_ids.empty? && group_ids.empty?

      from_group_sets(
        group_sets_for_users(user_ids) + group_ids.filter_map { |gid| expand_group(gid) },
      )
    end

    def for_users(user_ids)
      ids = Array(user_ids).compact.uniq
      return public_audience if ids.empty?

      from_group_sets(group_sets_for_users(ids))
    end

    def for_cook_options(opts)
      if opts.key?(:hashtag_destination)
        destination = opts[:hashtag_destination]
        destination.respond_to?(:hashtag_audience) ? destination.hashtag_audience : public_audience
      elsif opts.key?(:topic_id)
        if opts[:topic_id].present?
          for_topic(Topic.with_deleted.includes(:category).find_by(id: opts[:topic_id]))
        else
          public_audience
        end
      elsif opts.key?(:post_id)
        if opts[:post_id].present?
          for_topic(Post.with_deleted.includes(topic: :category).find_by(id: opts[:post_id])&.topic)
        else
          public_audience
        end
      end
    end

    private

    def group_sets_for_users(user_ids)
      ids = Array(user_ids).uniq
      return [] if ids.empty?
      return [expand_group(Group::AUTO_GROUPS[:trust_level_0])] if ids.size > MAX_GROUP_SETS

      suppress_admin = SiteSetting.suppress_secured_categories_from_admin
      users =
        User.where(id: ids.compact).pluck(:id, :admin, :moderator, :trust_level).index_by(&:first)
      checked_ids = users.values.reject { |_, admin, _, _| admin && !suppress_admin }.map(&:first)
      stored_groups_by_user =
        if checked_ids.any?
          GroupUser
            .where(user_id: checked_ids)
            .pluck(:user_id, :group_id)
            .group_by(&:first)
            .transform_values { |rows| rows.map(&:last) }
        else
          {}
        end

      ids.filter_map do |uid|
        row = users[uid]
        next expand_group(Group::AUTO_GROUPS[:trust_level_0]) if row.nil?

        _, admin, moderator, trust_level = row
        next nil if admin && !suppress_admin

        groups = (stored_groups_by_user[uid] || []) | Group.desired_trust_level_groups(trust_level)
        groups |= [Group::AUTO_GROUPS[:moderators], Group::AUTO_GROUPS[:staff]] if moderator
        groups |= [Group::AUTO_GROUPS[:admins], Group::AUTO_GROUPS[:staff]] if admin
        groups
      end
    end
  end
end
