# frozen_string_literal: true

module Boards
  class CardNotesProcessor
    include ::CookedProcessorMixin

    # No @model or @category_id: oneboxes resolve as an anonymous user, because
    # a card's readers may not be able to see everything its editor can.
    def initialize(card)
      @opts = {}
      @previous_cooked = card.cooked_notes.to_s
      @doc = Loofah.html5_fragment(@previous_cooked)
    end

    def run!
      post_process_oneboxes
    end
  end
end
