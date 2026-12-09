# frozen_string_literal: true

module MemberOnboarding
  class Item < ActiveRecord::Base
    self.table_name = "member_onboarding_items"

    MAX_ITEMS = 50
    SEEDS = {
      "profile_picture" => {
        link_type: "account",
        selected: true,
      },
      "profile" => {
        link_type: "profile",
        selected: true,
      },
      "guidelines" => {
        link_type: "custom",
        url: "/guidelines",
        selected: true,
      },
      "notifications" => {
        link_type: "notifications",
      },
    }.freeze
    EDITABLE_FIELDS = %w[title description link_type url button_text].freeze

    def self.seed!
      return if where(seed_key: SEEDS.keys).count == SEEDS.size

      fresh = !exists?
      SEEDS.each_with_index do |(seed_key, seed), index|
        next if exists?(seed_key:)
        create!(seed_key:, position: (index if fresh && seed[:selected]))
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
      seed = SEEDS.fetch(seed_key)
      case field
      when "link_type"
        seed[:link_type]
      when "url"
        seed[:url] || LinkTypes.settings_path(seed[:link_type])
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
