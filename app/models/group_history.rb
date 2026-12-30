# frozen_string_literal: true

class GroupHistory < ActiveRecord::Base
  belongs_to :group
  belongs_to :acting_user, class_name: "User"
  belongs_to :target_user, class_name: "User"

  validates :acting_user_id, presence: true
  validates :group_id, presence: true
  validates :action, presence: true

  def self.actions
    @actions ||=
      Enum.new(
        change_group_setting: 1,
        add_user_to_group: 2,
        remove_user_from_group: 3,
        make_user_group_owner: 4,
        remove_user_as_group_owner: 5,
      )
  end

  def self.filters
    %i[acting_user target_user action subject subject_contains start_date end_date]
  end

  def self.with_filters(group, params = {})
    records =
      includes(:acting_user, :target_user).where(group_id: group.id).order(
        created_at: :desc,
        id: :desc,
      )

    if params.present?
      records = records.where(action: actions[params[:action].to_sym]) if params[:action].present?
      records = records.where(subject: params[:subject]) if params[:subject].present?

      if params[:subject_contains].present?
        term = sanitize_sql_like(params[:subject_contains])
        records = records.where("subject ILIKE ?", "%#{term}%")
      end

      if params[:start_date].present? || params[:end_date].present?
        from = filter_time(params, :start_date)
        to = filter_time(params, :end_date)
        records = records.where(created_at: from...to)
      end

      %i[acting_user target_user].each do |filter|
        if params[filter].present?
          user = User.where(username_lower: User.normalize_username(params[filter]))
          records = records.where("#{filter}_id" => user.select(:id))
        end
      end
    end

    records
  end

  def self.filter_time(params, key)
    Time.iso8601(params[key]) if params[key].present?
  rescue ArgumentError
    raise Discourse::InvalidParameters.new(key)
  end
  private_class_method :filter_time
end

# == Schema Information
#
# Table name: group_histories
#
#  id             :integer          not null, primary key
#  action         :integer          not null
#  new_value      :text
#  prev_value     :text
#  subject        :string
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  acting_user_id :integer          not null
#  group_id       :integer          not null
#  target_user_id :integer
#
# Indexes
#
#  index_group_histories_on_acting_user_id  (acting_user_id)
#  index_group_histories_on_action          (action)
#  index_group_histories_on_group_id        (group_id)
#  index_group_histories_on_target_user_id  (target_user_id)
#
