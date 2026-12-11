# frozen_string_literal: true

class FormTemplateLocalization < ActiveRecord::Base
  include LocaleMatchable

  belongs_to :form_template

  normalizes :locale, with: ->(value) { value.tr("-", "_") }
  validates :locale, presence: true, length: { maximum: 20 }
  validates :form_template_id, uniqueness: { scope: :locale }
end

# == Schema Information
#
# Table name: form_template_localizations
#
#  id               :bigint           not null, primary key
#  form_template_id :bigint           not null
#  locale           :string(20)       not null
#  entries          :jsonb            not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#
# Indexes
#
#  idx_on_form_template_id_locale_26f46e9b56  (form_template_id,locale) UNIQUE
#
