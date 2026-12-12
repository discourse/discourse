# frozen_string_literal: true

module DiscourseAi::AiBot::UserFlair
  GROUP_NAME = "discourse_ai_users"
  FLAIR_ICON = "discourse-ai"

  def self.sync_all!
    group = Group.find_by(name: GROUP_NAME)
    preserve_historical_group_users!(group) if group
    user_ids = associated_user_ids
    return if user_ids.empty? && !group

    if user_ids.any?
      group = ensure_group!
      added_user_ids = group.bulk_add(user_ids, automatic: true)
      # Only new members, so admin flair changes survive re-seeding
      User.where(id: added_user_ids).update_all(flair_group_id: group.id) if added_user_ids.present?
    end

    stale_users = group.group_users
    stale_users = stale_users.where.not(user_id: user_ids) if user_ids.any?
    stale_user_ids = stale_users.pluck(:user_id)
    remove_users!(group, stale_user_ids) if stale_user_ids.any?
  end

  def self.sync_user_ids!(user_ids)
    user_ids = user_ids.compact.uniq
    return if user_ids.empty?

    associated_user_ids = associated_user_ids(user_ids:).to_set

    User
      .where(id: user_ids)
      .find_each { |user| sync_user!(user, associated: associated_user_ids.include?(user.id)) }
  end

  def self.sync_user!(user, associated:)
    if associated
      group = ensure_group!
      return if group.group_users.exists?(user_id: user.id)
      group.add(user, automatic: true)
      user.update!(flair_group_id: group.id)
    elsif group = Group.find_by(name: GROUP_NAME)
      remove_users!(group, [user.id])
    end
  end
  private_class_method :sync_user!

  # Bots showing the AI flair go back to the default bots flair
  def self.remove_users!(group, user_ids)
    flair_user_ids = User.where(id: user_ids, flair_group_id: group.id).pluck(:id)
    group.bulk_remove(user_ids)
    User.bot_users.where(id: flair_user_ids).update_all(flair_group_id: Group::AUTO_GROUPS[:bots])
  end
  private_class_method :remove_users!

  def self.preserve_historical_group_users!(group)
    associated_ids = AiAgent.with_user.pluck(:user_id).concat(LlmModel.with_user.pluck(:user_id))
    user_ids =
      group.group_users.where("user_id <= 0").where.not(user_id: associated_ids).pluck(:user_id)

    user_ids.each do |user_id|
      field =
        UserCustomField.find_or_initialize_by(
          user_id:,
          name: DiscourseAi::AiBot::HISTORICAL_AI_USER_CUSTOM_FIELD,
        )
      field.value = "true"
      field.save! if field.changed?
    end
  end
  private_class_method :preserve_historical_group_users!

  def self.associated_user_ids(user_ids: nil)
    agents = AiAgent.with_llm_replies.with_user
    models = LlmModel.with_user
    legacy_users = UserCustomField.where(name: DiscourseAi::AiBot::HISTORICAL_AI_USER_CUSTOM_FIELD)

    if user_ids
      agents = agents.where(user_id: user_ids)
      models = models.where(user_id: user_ids)
      legacy_users = legacy_users.where(user_id: user_ids)
    end

    agents.pluck(:user_id).concat(models.pluck(:user_id)).concat(legacy_users.pluck(:user_id)).uniq
  end
  private_class_method :associated_user_ids

  def self.ensure_group!
    group = Group.find_or_initialize_by(name: GROUP_NAME)
    group.bio_raw = I18n.t("discourse_ai.ai_bot.ai_users_bio") if group.bio_raw.blank?
    group.flair_icon = FLAIR_ICON if group.new_record?
    group.assign_attributes(
      automatic: true,
      full_name: I18n.t("discourse_ai.ai_bot.ai_users"),
      mentionable_level: Group::ALIAS_LEVELS[:nobody],
      messageable_level: Group::ALIAS_LEVELS[:nobody],
      visibility_level: Group.visibility_levels[:staff],
      members_visibility_level: Group.visibility_levels[:staff],
    )
    group.save! if group.changed?
    group
  rescue ActiveRecord::RecordNotUnique
    retry
  end
  private_class_method :ensure_group!
end
