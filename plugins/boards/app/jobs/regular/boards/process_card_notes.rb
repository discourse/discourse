# frozen_string_literal: true

module Jobs
  module Boards
    class ProcessCardNotes < ::Jobs::Base
      def execute(args)
        return unless SiteSetting.boards_enabled?

        card = ::Boards::Card.find_by(id: args[:card_id])
        return if card.blank? || card.cooked_notes.blank? || card.board.archived?

        processor = ::Boards::CardNotesProcessor.new(card)
        processor.run!
        return unless processor.dirty?

        # Skip the write if the notes were edited again while oneboxes were fetched.
        ::Boards::Card.where(id: card.id, cooked_notes: card.cooked_notes).update_all(
          cooked_notes: processor.html,
        )
      end
    end
  end
end
