# frozen_string_literal: true

module Jobs
  module Boards
    class CookCardNotes < ::Jobs::Onceoff
      def execute_onceoff(args)
        ::Boards::Card
          .where.not(notes: [nil, ""])
          .where(cooked_notes: nil)
          .find_each do |card|
            card.cook_notes

            # A concurrent edit cooks its own notes, so only fill in cards it hasn't touched.
            cooked =
              ::Boards::Card.where(id: card.id, notes: card.notes, cooked_notes: nil).update_all(
                cooked_notes: card.cooked_notes,
              )
            card.enqueue_notes_processing(card.updated_by_id) if cooked > 0
          end
      end
    end
  end
end
