# frozen_string_literal: true

class UserField < ActiveRecord::Base
  include AnonCacheInvalidator
  include HasDeprecatedColumns
  include HasSanitizableFields

  FLAG_ATTRIBUTES = %w[editable show_on_profile show_on_signup show_on_user_card searchable].freeze

  # The HTML spec's "valid floating-point number", i.e. what a number input submits. Written to
  # work as both a Ruby and a PostgreSQL regex. The short exponent keeps SQL casts in range.
  NUMBER_VALUE_PATTERN = '-?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][-+]?\d{1,3})?'
  NUMBER_VALUE_REGEX = /\A#{NUMBER_VALUE_PATTERN}\z/

  deprecate_column :required, drop_from: "3.3"
  self.ignored_columns += %i[field_type]

  validates :description, presence: true
  validates :name, presence: { unless: -> { field_type == "confirm" } }
  has_many :user_field_options, dependent: :destroy
  has_one :directory_column, dependent: :destroy
  accepts_nested_attributes_for :user_field_options

  before_save :sanitize_description
  after_create :update_required_fields_version
  after_update :update_required_fields_version, if: -> { saved_change_to_requirement? }
  after_save :queue_index_search

  scope :public_fields, -> { where(show_on_profile: true).or(where(show_on_user_card: true)) }
  scope :required, -> { not_optional }
  scope :user_editable_text_fields, -> { where(field_type: %w[text textarea]) }

  enum :requirement, { optional: 0, for_all_users: 1, on_signup: 2 }.freeze
  enum :field_type_enum,
       { text: 0, confirm: 1, dropdown: 2, multiselect: 3, textarea: 4, date: 5, number: 6 }.freeze
  alias_attribute :field_type, :field_type_enum

  def self.max_length
    2048
  end

  def self.cast_value(field_type, value)
    case field_type
    when "confirm"
      HasCustomFields::Helpers::CUSTOM_FIELD_TRUE.include?(value)
    when "number"
      cast_number(value)
    else
      value
    end
  end

  # Returns an Integer or Float for a stored number field value, or nil if it isn't a number.
  def self.cast_number(value)
    return if !value.is_a?(String) || !NUMBER_VALUE_REGEX.match?(value)

    number = value.to_f
    return if !number.finite?

    number == number.truncate ? number.to_i : number
  end

  # Values are stored as text, so number fields need this cast to sort numerically in SQL.
  # Values that aren't numbers become NULL instead of raising.
  def self.number_value_sql(value_column)
    pattern = ActiveRecord::Base.connection.quote("^#{NUMBER_VALUE_PATTERN}$")
    "(CASE WHEN #{value_column} ~ #{pattern} THEN #{value_column}::numeric END)"
  end

  def required?
    !optional?
  end

  def accepts_value?(value)
    accepted_values([value]).any?
  end

  def accepted_values(values)
    candidates =
      Array
        .wrap(values)
        .select { |value| value.is_a?(String) && value.length <= self.class.max_length }
    return [] if candidates.empty?

    case field_type
    when "dropdown", "multiselect"
      option_values = user_field_options.map(&:value).to_set
      candidates.select { |value| option_values.include?(value) }
    when "number"
      candidates.select { |value| !self.class.cast_number(value).nil? }
    else
      candidates
    end
  end

  def queue_index_search
    Jobs.enqueue(:index_user_fields_for_search, user_field_id: id)
  end

  private

  def update_required_fields_version
    return if !for_all_users?

    UserRequiredFieldsVersion.create
    Discourse.request_refresh!
  end

  def sanitize_description
    if description_changed?
      self.description = sanitize_field(description, additional_attributes: ["target"])
    end
  end
end

# == Schema Information
#
# Table name: user_fields
#
#  id                :integer          not null, primary key
#  description       :string           not null
#  editable          :boolean          default(FALSE), not null
#  external_name     :string
#  external_type     :string
#  field_type_enum   :integer          not null
#  name              :string           not null
#  position          :integer          default(0)
#  required          :boolean          default(TRUE), not null
#  requirement       :integer          default("optional"), not null
#  searchable        :boolean          default(FALSE), not null
#  show_on_profile   :boolean          default(FALSE), not null
#  show_on_signup    :boolean          default(TRUE), not null
#  show_on_user_card :boolean          default(FALSE), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#
