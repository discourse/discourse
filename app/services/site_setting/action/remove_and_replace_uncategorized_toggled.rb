# frozen_string_literal: true

# Since the upcoming change for removing and replacing the uncategorized category
# is now Permanent, we only follow the `enabled` path, and the `disabled` path is no longer
# present.
class SiteSetting::Action::RemoveAndReplaceUncategorizedToggled < Service::ActionBase
  def call
    category_id = SiteSetting.uncategorized_category_id

    if category_id == -1
      remove_unused_converted_category
    else
      convert_legacy_category(category_id)
    end
  end

  private

  # An earlier promotion could clear the special category ID and leave the row
  # behind. The snapshot tells us which category that was.
  def remove_unused_converted_category
    snapshot =
      UpcomingChangeEvent
        .where(
          upcoming_change_name: :remove_and_replace_uncategorized,
          event_type: %i[manual_opt_in automatically_promoted],
        )
        .where.not(event_data: nil)
        .last
        &.event_data
    return unless snapshot&.dig("allow_uncategorized_topics") == false

    Category.transaction do
      category = Category.lock.find_by(id: snapshot["uncategorized_category_id"])
      remove_unused_uncategorized_seed(category) if category
    end
  end

  # Convert the category in place so existing topics and links keep working.
  def convert_legacy_category(category_id)
    Category.transaction(requires_new: true) do
      category = Category.lock.find_by(id: category_id)
      allowed = SiteSetting.allow_uncategorized_topics

      # Keep Uncategorized as the implicit composer default for sites that used it.
      if category && allowed && SiteSetting.default_composer_category.blank?
        SiteSetting.set_and_log(:default_composer_category, category.id.to_s)
      end

      # Uncategorized skips the About topic by virtue of being special. Keep that
      # exemption on the category itself before clearing the special ID.
      category&.upsert_custom_fields(Category::SKIP_DEFINITION_CUSTOM_FIELD => true)
      SiteSetting.set_and_log(:uncategorized_category_id, -1)
      SiteSetting.set_and_log(:allow_uncategorized_topics, false)
      remove_unused_uncategorized_seed(category) if category && !allowed
    end

    Site.clear_cache
  rescue StandardError
    # Reload the settings after a rollback so the next run still sees the legacy ID.
    SiteSetting.refresh!
    raise
  end

  # A category can look empty and still be in use as the composer default,
  # or have deleted topics that staff could restore.
  def remove_unused_uncategorized_seed(category)
    guardian = Discourse.system_user.guardian
    return unless guardian.can_delete_category?(category)
    return if SiteSetting.default_composer_category.to_i == category.id
    return unless pristine?(category)

    CategoryDestroyer.destroy(guardian, category)
  end

  def pristine?(category)
    category.user_id == Discourse::SYSTEM_USER_ID &&
      category.name == I18n.t("uncategorized_category_name", locale: SiteSetting.default_locale) &&
      category.description.blank? && category.category_groups.none? &&
      category.embeddable_hosts.none? && !category.topics.with_deleted.exists?
  end
end
