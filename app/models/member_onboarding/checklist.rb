# frozen_string_literal: true

module MemberOnboarding
  class Checklist
    def self.load
      new(Item.all.to_a)
    end

    def initialize(records)
      @records = records
    end

    def items
      @items ||= @records.select(&:position).sort_by { |item| [item.position, item.id] }
    end

    def suggestions
      @records.select { |item| item.position.nil? && item.seeded? }.sort_by(&:id)
    end

    def records_by_id
      @records_by_id ||= @records.index_by(&:id)
    end

    def find_item(id)
      items.find { |item| item.id == id }
    end

    def revision
      Digest::SHA1.hexdigest(
        @records
          .sort_by(&:id)
          .map do |item|
            [item.id, item.position, *item.attributes.values_at(*Item::EDITABLE_FIELDS)]
          end
          .to_json,
      )
    end

    def as_admin_json
      {
        items: items.map(&:as_checklist_json),
        suggestions: suggestions.map(&:as_checklist_json),
        revision:,
        unmodified_seed_ids: @records.select(&:unmodified_seed?).map(&:id),
      }
    end

    def as_member_json(user)
      state = user.member_onboarding_user_state
      completed_ids = user.member_onboarding_user_items.completed.pluck(:item_id)
      {
        items: items.map(&:as_checklist_json),
        completed_ids: items.map(&:id) & completed_ids,
        minimized: state&.minimized || false,
        dismissed: state&.dismissed_at.present?,
      }
    end
  end
end
