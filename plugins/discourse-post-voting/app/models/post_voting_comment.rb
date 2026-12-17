# frozen_string_literal: true

class PostVotingComment < ActiveRecord::Base
  include Trashable
  include HasCustomFields

  # Bump this when changing MARKDOWN_FEATURES or MARKDOWN_IT_RULES
  COOKED_VERSION = 1

  belongs_to :post
  belongs_to :user

  before_save { ensure_last_editor_id }

  validates :post_id, presence: true
  validates :user_id, presence: true
  validates :raw, presence: true
  validates :cooked, presence: true, unless: :raw_exceeds_max_length?
  validates :cooked_version, presence: true, unless: :raw_exceeds_max_length?

  validate :ensure_can_comment, on: [:create]

  validates_with PostVotingCommentValidator

  before_validation :normalize_raw, if: :will_save_change_to_raw?
  before_validation :cook_raw, if: :will_save_change_to_raw?, unless: :raw_exceeds_max_length?

  has_many :votes, class_name: "PostVotingVote", as: :votable, dependent: :delete_all

  MARKDOWN_FEATURES = %w[censored emoji]

  MARKDOWN_IT_RULES = %w[emphasis backticks linkify link]

  NEWLINES_REGEX = /(\n)+/
  private_constant :NEWLINES_REGEX

  def self.normalize_raw(raw)
    raw.to_s.gsub(NEWLINES_REGEX, " ")
  end

  def self.cook(raw)
    raw.gsub!(NEWLINES_REGEX, " ")
    PrettyText.cook(raw, features_override: MARKDOWN_FEATURES, markdown_it_rules: MARKDOWN_IT_RULES)
  end

  def url
    Post.find(post_id).url
  end

  def full_url
    "#{Discourse.base_url}#{url}"
  end

  private

  def normalize_raw
    self.raw = self.class.normalize_raw(raw) if raw.present?
  end

  def cook_raw
    self.cooked = self.class.cook(raw)
    self.cooked_version = COOKED_VERSION #TODO automatic rebaking once version is bumped
  end

  def raw_exceeds_max_length?
    raw.to_s.length > SiteSetting.post_voting_comment_max_raw_length
  end

  def ensure_can_comment
    if !SiteSetting.post_voting_comment_enabled
      errors.add(:base, I18n.t("post_voting.comment.errors.disabled"))
    elsif !post.is_post_voting_topic?
      errors.add(:base, I18n.t("post_voting.comment.errors.post_voting_not_enabled"))
    elsif post.reply_to_post_number.present?
      errors.add(:base, I18n.t("post_voting.comment.errors.not_permitted"))
    elsif self.class.where(post_id: post_id).count >= SiteSetting.post_voting_comment_limit_per_post
      errors.add(
        :base,
        I18n.t(
          "post_voting.comment.errors.limit_exceeded",
          limit: SiteSetting.post_voting_comment_limit_per_post,
        ),
      )
    end
  end

  def ensure_last_editor_id
    self.last_editor_id ||= user_id
  end
end

# == Schema Information
#
# Table name: post_voting_comments
#
#  id             :bigint           not null, primary key
#  cooked         :text             not null
#  cooked_version :integer
#  deleted_at     :datetime
#  qa_vote_count  :integer          default(0)
#  raw            :text             not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  deleted_by_id  :integer
#  last_editor_id :integer          not null
#  post_id        :integer          not null
#  user_id        :integer          not null
#
# Indexes
#
#  index_post_voting_comments_on_deleted_by_id   (deleted_by_id) WHERE (deleted_by_id IS NOT NULL)
#  index_post_voting_comments_on_last_editor_id  (last_editor_id)
#  index_post_voting_comments_on_post_id         (post_id)
#  index_post_voting_comments_on_user_id         (user_id)
#  post_voting_comments_deleted_by_id_idx        (deleted_by_id) WHERE (deleted_by_id IS NOT NULL)
#  post_voting_comments_post_id_idx              (post_id)
#  post_voting_comments_user_id_idx              (user_id)
#
