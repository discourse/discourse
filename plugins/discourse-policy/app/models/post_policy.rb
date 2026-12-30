# frozen_string_literal: true

class PostPolicy < ActiveRecord::Base
  belongs_to :post

  has_many :post_policy_groups, dependent: :destroy
  has_many :groups, through: :post_policy_groups
  has_many :policy_users

  enum :renew_interval, { monthly: 0, quarterly: 1, yearly: 2 }

  validate :post_cannot_be_wiki

  before_save :bump_policy

  def accepted_by
    return User.none if !groups.exists?

    User.activated.not_suspended.where(id: accepted_policy_users.select(:user_id)).order(:id)
  end

  def revoked_by
    return User.none if !groups.exists?

    User.activated.not_suspended.where(id: revoked_policy_users.select(:user_id)).order(:id)
  end

  def not_accepted_by
    return User.none if !groups.exists?

    policy_group_users.where.not(id: accepted_policy_users.select(:user_id))
  end

  def emailed_by
    return User.none unless groups.exists?

    emails_enabled_users.where.not(id: accepted_policy_users.select(:user_id))
  end

  def emailed_by_always
    return User.none unless groups.exists?

    emails_enabled_always_users.where.not(id: accepted_policy_users.select(:user_id))
  end

  def emailed_by_when_away
    return User.none unless groups.exists?

    emails_enabled_when_away_users.where.not(id: accepted_policy_users.select(:user_id))
  end

  def add_users_group
    return if add_users_to_group.blank?

    Group.find_by(id: add_users_to_group)
  end

  def copy_to(target_post)
    transaction do
      PostPolicy.where(post: target_post).destroy_all
      copy = dup
      copy.update!(post: target_post, groups: groups)
      acceptances =
        policy_users.map { |user| user.attributes.except("id").merge("post_policy_id" => copy.id) }
      PolicyUser.insert_all!(acceptances) if acceptances.present?
      target_post.custom_fields[DiscoursePolicy::HAS_POLICY] = true
      target_post.save_custom_fields
      target_post.association(:post_policy).reset
    end
  end

  def accepted_policy_users
    policy_users.accepted.with_version(version)
  end

  private

  def bump_policy
    self.last_bumped_at = Time.current if version_changed?
  end

  def post_cannot_be_wiki
    errors.add(:base, I18n.t("discourse_policy.errors.policy_cannot_be_wiki")) if post&.wiki?
  end

  def emails_enabled_users
    policy_group_users(should_order: false).joins(:user_option).where(
      "
        (user_options.policy_email_frequency = ?)
        OR (user_options.policy_email_frequency = ? and users.last_seen_at < ?)",
      UserOption.policy_email_frequencies[:always],
      UserOption.policy_email_frequencies[:when_away],
      10.minutes.ago,
    )
  end

  def emails_enabled_always_users
    policy_group_users.joins(:user_option).where(
      "user_options.policy_email_frequency = ?",
      UserOption.policy_email_frequencies[:always],
    )
  end

  def emails_enabled_when_away_users
    policy_group_users
      .joins(:user_option)
      .where(
        "user_options.policy_email_frequency = ?",
        UserOption.policy_email_frequencies[:when_away],
      )
      .where("users.last_seen_at < ?", 10.minutes.ago)
  end

  def revoked_policy_users
    policy_users.revoked.with_version(version)
  end

  def policy_group_users(should_order: true)
    query =
      User
        .activated
        .not_suspended
        .joins(:group_users)
        .joins("JOIN post_policy_groups on post_policy_groups.group_id = group_users.group_id")
        .where("post_policy_groups.post_policy_id = ?", id)
        .distinct

    query = query.order(:id) if should_order
    query
  end
end

# == Schema Information
#
# Table name: post_policies
#
#  id                 :bigint           not null, primary key
#  add_users_to_group :integer
#  last_bumped_at     :datetime
#  last_reminded_at   :datetime
#  next_renew_at      :datetime
#  private            :boolean          default(FALSE), not null
#  reminder           :string
#  renew_days         :integer
#  renew_interval     :integer
#  renew_start        :datetime
#  version            :string
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  post_id            :bigint           not null
#
