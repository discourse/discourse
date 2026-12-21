# frozen_string_literal: true

class HashtagAudience
  PUBLIC = { "type" => "public" }.freeze
  MAX_AUDIENCE_GUARDIANS = 30

  class AudienceUser < ::User
    attr_writer :audience_group_ids, :audience_anonymous

    def self.build(group_ids:, admin: false, moderator: false, anonymous: false, trust_level: 0)
      user = new(admin:, moderator:, trust_level:)
      user.audience_group_ids = group_ids
      user.audience_anonymous = anonymous
      user.readonly!
      user
    end

    def group_ids
      @audience_group_ids || []
    end

    def human?
      true
    end

    def bot?
      false
    end

    def anonymous?
      false
    end

    def groups
      Group.where(id: group_ids)
    end

    def in_any_groups?(target_group_ids)
      return false if target_group_ids.blank?

      (group_ids & target_group_ids).any?
    end

    def secure_category_ids
      if admin? && !SiteSetting.suppress_secured_categories_from_admin
        Category.unscoped.where(read_restricted: true).pluck(:id).sort
      elsif @audience_anonymous
        []
      else
        CategoryGroup.where(group_id: group_ids).distinct.pluck(:category_id).sort
      end
    end
  end

  class AudienceGuardian < Guardian
    attr_reader :audience_group_ids, :audience_context

    def initialize(
      group_ids:,
      admin: false,
      moderator: false,
      anonymous: false,
      trust_level: 0,
      audience_context: nil
    )
      @audience_group_ids = group_ids
      @audience_context = audience_context
      @authenticated = !anonymous
      super(AudienceUser.build(group_ids:, admin:, moderator:, anonymous:, trust_level:))
    end

    def authenticated?
      @authenticated
    end

    def anonymous?
      !@authenticated
    end

    def is_admin?
      @user.admin?
    end

    def is_moderator?
      @user.moderator?
    end

    def is_staff?
      @user.staff?
    end

    def is_staged?
      false
    end
  end

  class << self
    def for_category(category)
      return PUBLIC if category.nil? || !category.read_restricted?

      { "type" => "category", "id" => category.id }
    end

    def for_topic(topic)
      return PUBLIC if topic.nil?
      return { "type" => "topic", "id" => topic.id } if topic.private_message? && topic.id.present?

      for_category(topic.category)
    end

    def for_topic_id(topic_id)
      topic = Topic.with_deleted.includes(:category).find_by(id: topic_id)
      for_topic(topic)
    end

    def for_post(post)
      audience = for_topic(post&.topic)
      if post&.rendering_user_id.present?
        audience = audience.merge("user_ids" => [post.rendering_user_id])
      end
      audience
    end

    def for_groups(group_ids)
      ids = Array(group_ids).map(&:to_i).uniq
      return PUBLIC if ids.empty? || ids.include?(Group::AUTO_GROUPS[:everyone])

      { "type" => "groups", "ids" => ids }
    end

    def for_users(user_ids)
      ids = Array(user_ids).uniq
      return PUBLIC if ids.empty?

      { "type" => "users", "ids" => ids }
    end

    def for_cook_options(opts)
      return opts[:hashtag_audience] if opts[:hashtag_audience].present?
      return for_topic_id(opts[:topic_id]) if opts[:topic_id].present?

      if opts[:post_id].present?
        post = Post.with_deleted.includes(topic: :category).find_by(id: opts[:post_id])
        return for_post(post)
      end

      nil
    end

    def guardians_for(audience)
      return [public_guardian] if !audience.is_a?(Hash)

      type = (audience["type"] || audience[:type]).to_s
      context = (audience["context"] || audience[:context]).presence
      guardians =
        case type
        when "public"
          [public_guardian]
        when "category"
          guardians_for_category(audience["id"] || audience[:id])
        when "topic"
          guardians_for_topic(audience["id"] || audience[:id])
        when "groups"
          guardians_for_groups(audience["ids"] || audience[:ids], context:)
        when "users"
          guardians_for_users(audience["ids"] || audience[:ids])
        else
          [public_guardian]
        end

      extra_user_ids = audience["user_ids"] || audience[:user_ids]
      guardians = guardians + guardians_for_users(extra_user_ids) if extra_user_ids.present?

      return [public_guardian] if guardians.empty? || guardians.size > MAX_AUDIENCE_GUARDIANS

      guardians
    end

    def public_guardian
      if SiteSetting.login_required?
        AudienceGuardian.new(
          group_ids: [
            Group::AUTO_GROUPS[:trust_level_0],
            Group::AUTO_GROUPS[:logged_in_users],
            Group::AUTO_GROUPS[:everyone],
          ],
          anonymous: false,
        )
      else
        AudienceGuardian.new(
          group_ids: [Group::AUTO_GROUPS[:anonymous_users], Group::AUTO_GROUPS[:everyone]],
          anonymous: true,
        )
      end
    end

    private

    def guardians_for_category(category_id)
      category = Category.find_by(id: category_id)
      return [public_guardian] if category.nil? || !category.read_restricted?

      group_ids = CategoryGroup.where(category_id: category.id).distinct.pluck(:group_id)
      return guardians_for_group(Group::AUTO_GROUPS[:admins]) if group_ids.empty?

      guardians_for_groups(group_ids)
    end

    def guardians_for_topic(topic_id)
      topic = Topic.with_deleted.includes(:category).find_by(id: topic_id)
      return [public_guardian] if topic.nil?
      return guardians_for_category(topic.category_id) if !topic.private_message?

      user_ids = topic.topic_allowed_users.pluck(:user_id)
      group_ids = topic.topic_allowed_groups.pluck(:group_id)

      guardians = []
      guardians.concat(guardians_for_users(user_ids)) if user_ids.any?
      guardians.concat(guardians_for_groups(group_ids)) if group_ids.any?
      guardians.presence || [public_guardian]
    end

    def guardians_for_groups(group_ids, context: nil)
      ids = Array(group_ids).map(&:to_i).uniq
      return [public_guardian] if ids.empty? || ids.size > MAX_AUDIENCE_GUARDIANS
      return [public_guardian] if ids.include?(Group::AUTO_GROUPS[:everyone])

      ids.flat_map { |gid| guardians_for_group(gid, context:) }
    end

    def guardians_for_group(group_id, context: nil)
      case group_id
      when Group::AUTO_GROUPS[:everyone], Group::AUTO_GROUPS[:anonymous_users]
        [public_guardian]
      when Group::AUTO_GROUPS[:admins]
        [
          AudienceGuardian.new(
            group_ids: [
              Group::AUTO_GROUPS[:admins],
              Group::AUTO_GROUPS[:staff],
              Group::AUTO_GROUPS[:logged_in_users],
              Group::AUTO_GROUPS[:trust_level_0],
              Group::AUTO_GROUPS[:everyone],
            ],
            admin: true,
            audience_context: context,
          ),
        ]
      when Group::AUTO_GROUPS[:moderators]
        [
          AudienceGuardian.new(
            group_ids: [
              Group::AUTO_GROUPS[:moderators],
              Group::AUTO_GROUPS[:staff],
              Group::AUTO_GROUPS[:logged_in_users],
              Group::AUTO_GROUPS[:trust_level_0],
              Group::AUTO_GROUPS[:everyone],
            ],
            moderator: true,
            audience_context: context,
          ),
        ]
      when Group::AUTO_GROUPS[:staff]
        guardians_for_group(Group::AUTO_GROUPS[:admins], context:) +
          guardians_for_group(Group::AUTO_GROUPS[:moderators], context:)
      when Group::AUTO_GROUPS[:trust_level_4]
        [
          AudienceGuardian.new(
            group_ids: trust_level_groups(4),
            trust_level: 4,
            audience_context: context,
          ),
        ]
      when Group::AUTO_GROUPS[:trust_level_3]
        [
          AudienceGuardian.new(
            group_ids: trust_level_groups(3),
            trust_level: 3,
            audience_context: context,
          ),
        ]
      when Group::AUTO_GROUPS[:trust_level_2]
        [
          AudienceGuardian.new(
            group_ids: trust_level_groups(2),
            trust_level: 2,
            audience_context: context,
          ),
        ]
      when Group::AUTO_GROUPS[:trust_level_1]
        [
          AudienceGuardian.new(
            group_ids: trust_level_groups(1),
            trust_level: 1,
            audience_context: context,
          ),
        ]
      when Group::AUTO_GROUPS[:trust_level_0], Group::AUTO_GROUPS[:logged_in_users]
        [AudienceGuardian.new(group_ids: trust_level_groups(0), audience_context: context)]
      else
        [
          AudienceGuardian.new(
            group_ids: [group_id, *trust_level_groups(0)].uniq,
            audience_context: context,
          ),
        ]
      end
    end

    def guardians_for_users(user_ids)
      ids = Array(user_ids).uniq
      return [public_guardian] if ids.empty? || ids.size > MAX_AUDIENCE_GUARDIANS

      users_by_id = User.where(id: ids.compact).index_by(&:id)
      ids.map do |uid|
        user = users_by_id[uid]
        user ? Guardian.new(user) : public_guardian
      end
    end

    def trust_level_groups(level)
      levels = (0..level).map { |tl| Group::AUTO_GROUPS[:"trust_level_#{tl}"] }
      [*levels, Group::AUTO_GROUPS[:logged_in_users], Group::AUTO_GROUPS[:everyone]]
    end
  end
end
