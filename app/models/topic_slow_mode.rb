# frozen_string_literal: true

class TopicSlowMode < ActiveRecord::Base
  MAX_NOTICE_LENGTH = 3000

  belongs_to :topic, -> { with_deleted }, touch: true

  validates :topic_id, presence: true, uniqueness: true
  validates :notice, length: { maximum: MAX_NOTICE_LENGTH }, allow_blank: true

  before_save :normalize_fields
  before_save :cook_notice

  def allowed_groups
    return [] if allowed_group_ids.blank?

    Group.where(id: allowed_group_ids).order(:name).to_a
  end

  def empty_settings?
    allowed_group_ids.blank? && notice.blank?
  end

  def self.restricted_error_message(topic, user)
    group_ids = topic&.topic_slow_mode&.allowed_group_ids
    visible_names =
      if group_ids.present?
        Group.visible_groups(user).where(id: group_ids).order(:name).pluck(:name)
      else
        []
      end

    if visible_names.present?
      groups =
        visible_names.to_sentence(
          words_connector: I18n.t("slow_mode.groups_list.words_connector"),
          two_words_connector: I18n.t("slow_mode.groups_list.two_words_connector"),
          last_word_connector: I18n.t("slow_mode.groups_list.last_word_connector"),
        )
      I18n.t("slow_mode.restricted_groups", groups:)
    else
      I18n.t("slow_mode.restricted_certain_groups")
    end
  end

  def self.remove_group!(group_id)
    topic_ids = DB.query_single(<<~SQL, group_id: group_id.to_i)
      UPDATE topic_slow_modes
      SET allowed_group_ids = array_remove(allowed_group_ids, :group_id),
          updated_at = CURRENT_TIMESTAMP
      WHERE :group_id = ANY(allowed_group_ids)
      RETURNING topic_id
    SQL

    Topic.where(id: topic_ids).update_all(updated_at: Time.zone.now) if topic_ids.present?
  end

  private

  def normalize_fields
    self.allowed_group_ids = Array(allowed_group_ids).map(&:to_i).reject(&:zero?).uniq
    self.notice = notice.to_s.strip.presence
  end

  def cook_notice
    return if !will_save_change_to_notice? && (notice.blank? || cooked_notice.present?)

    self.cooked_notice = notice.present? ? PrettyText.cook(notice) : nil
  end
end

# == Schema Information
#
# Table name: topic_slow_modes
#
#  id                :bigint           not null, primary key
#  allowed_group_ids :integer          default([]), not null, is an Array
#  cooked_notice     :text
#  notice            :text
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  topic_id          :bigint           not null
#
# Indexes
#
#  index_topic_slow_modes_on_topic_id  (topic_id) UNIQUE
#
