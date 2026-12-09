# frozen_string_literal: true

module MemberOnboarding
  class Item < ActiveRecord::Base
    self.table_name = "member_onboarding_items"

    MAX_ITEMS = 50
    SEED_LINK_TYPES = {
      "profile_picture" => "account",
      "profile" => "profile",
      "guidelines" => "custom",
      "notifications" => "notifications",
    }.freeze
    DEFAULT_SEEDS = %w[profile_picture profile guidelines].freeze
    EDITABLE_FIELDS = %w[title description link_type url button_text].freeze

    scope :selected, -> { where.not(position: nil).order(:position, :id) }
    scope :suggested, -> { where(position: nil).where.not(seed_key: nil).order(:id) }

    def self.seed!
      return if where(seed_key: SEED_LINK_TYPES.keys).count == SEED_LINK_TYPES.size

      fresh = !exists?
      SEED_LINK_TYPES.each_key do |seed_key|
        next if exists?(seed_key:)
        create!(seed_key:, position: fresh ? DEFAULT_SEEDS.index(seed_key) : nil)
      end
    end

    def seeded?
      seed_key.present?
    end

    def unmodified_seed?
      seeded? && EDITABLE_FIELDS.all? { |field| self[field].nil? }
    end

    def resolved(field)
      self[field] || (seed_default(field) if seeded?)
    end

    def assign_fields(fields)
      EDITABLE_FIELDS.each do |field|
        value = fields[field]
        self[field] = seeded? && value == seed_default(field) ? nil : value
      end
    end

    def as_checklist_json
      { id:, **EDITABLE_FIELDS.to_h { |field| [field.to_sym, resolved(field)] } }
    end

    private

    def seed_default(field)
      case field
      when "link_type"
        SEED_LINK_TYPES.fetch(seed_key)
      when "url"
        LinkTypes.settings_path(SEED_LINK_TYPES.fetch(seed_key)) || "/guidelines"
      else
        I18n.t("member_onboarding.items.#{seed_key}.#{field}")
      end
    end
  end
end

# == Schema Information
#
# Table name: member_onboarding_items
#
#  id          :bigint           not null, primary key
#  button_text :string(80)
#  description :string(1000)
#  link_type   :string(20)
#  position    :integer
#  seed_key    :string(50)
#  title       :string(120)
#  url         :string(2048)
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#
# Indexes
#
#  index_member_onboarding_items_on_seed_key  (seed_key) UNIQUE WHERE (seed_key IS NOT NULL)
#
