# frozen_string_literal: true

module DiscourseSolved::CategoryExtension
  extend ActiveSupport::Concern

  prepended do
    has_one :solved_category_setting,
            class_name: "DiscourseSolved::CategorySetting",
            dependent: :destroy,
            autosave: true,
            inverse_of: :category

    before_save :discard_legacy_solved_custom_fields, unless: :custom_fields_clean?
  end

  def solved_setting
    if association(:solved_category_setting).loaded?
      setting = solved_category_setting
      return setting if setting && !setting.destroyed?
      return DiscourseSolved::AcceptedAnswerCache::DEFAULT_SETTINGS
    end

    return DiscourseSolved::AcceptedAnswerCache::DEFAULT_SETTINGS if id.blank?

    DiscourseSolved::AcceptedAnswerCache.settings_for(id)
  end

  def solved_auto_close_hours
    [solved_setting.auto_close_hours, DiscourseSolved::MAX_AUTO_CLOSE_HOURS].min
  end

  def solved_auto_close_hours=(value)
    mutable_solved_setting.auto_close_hours =
      value.to_i.clamp(0, DiscourseSolved::MAX_AUTO_CLOSE_HOURS)
  end

  def enable_accepted_answers?
    solved_setting.enable_accepted_answers?
  end

  def enable_accepted_answers=(value)
    mutable_solved_setting.enable_accepted_answers = coerce_boolean(value)
  end

  def notify_on_staff_accept_solved?
    solved_setting.notify_on_staff_accept_solved?
  end

  def notify_on_staff_accept_solved=(value)
    mutable_solved_setting.notify_on_staff_accept_solved = coerce_boolean(value)
  end

  def empty_box_on_unsolved?
    solved_setting.empty_box_on_unsolved?
  end

  def empty_box_on_unsolved=(value)
    mutable_solved_setting.empty_box_on_unsolved = coerce_boolean(value)
  end

  def shared_issues_enabled?
    solved_setting.shared_issues_enabled?
  end

  def shared_issues_enabled=(value)
    mutable_solved_setting.shared_issues_enabled = coerce_boolean(value)
  end

  private

  # Stored rows are left alone: until the post-deploy migrations run, they may
  # hold writes from old processes that still have to be copied.
  def discard_legacy_solved_custom_fields
    legacy_fields = DiscourseSolved::LEGACY_CATEGORY_CUSTOM_FIELDS
    stored_fields = _custom_fields.where(name: legacy_fields).pluck(:name)
    custom_fields.except!(*(legacy_fields - stored_fields))
  end

  def mutable_solved_setting
    setting = solved_category_setting
    return setting if setting && !setting.destroyed?

    build_solved_category_setting
  end

  def coerce_boolean(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end
end
