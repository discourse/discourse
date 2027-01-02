# frozen_string_literal: true

module MemberOnboarding
  class Progress
    include ActiveModel::SerializerSupport

    attr_reader :items, :state

    def self.for_user(user)
      state = user.member_onboarding_user_state || UserState.new(user:)
      new(Checklist.load, state)
    end

    def initialize(checklist, state)
      @items = checklist.items
      @state = state
      @item_ids = items.map(&:id)
      @user_items = UserItem.where(user_id: state.user_id, item_id: @item_ids).index_by(&:item_id)
    end

    def completed_ids
      @item_ids.select { |id| @user_items[id]&.completed_at }
    end

    def record!(item_id:, completed:, clicked_item_id:, minimized:, dismissed:)
      now = Time.zone.now
      [item_id, clicked_item_id].compact.uniq.each do |id|
        entry = @user_items[id] ||= UserItem.new(user_id: state.user_id, item_id: id)
        entry.toggle(completed, now) if id == item_id
        entry.click(now) if id == clicked_item_id
        entry.save!
      end

      all_completed = items.any? && completed_ids.size == items.size
      state.seen_at ||= now if items.any? && !state.dismissed_at
      state.completed_at ||= now if all_completed
      if items.any? && @item_ids.all? { |id| @user_items[id]&.first_clicked_at }
        state.clicked_all_at ||= now
      end

      state.minimized = minimized unless minimized.nil?
      state.dismissed_at = nil if dismissed == false
      state.dismissed_at ||= now if dismissed || (completed && all_completed)
      state.save!
    end
  end
end
