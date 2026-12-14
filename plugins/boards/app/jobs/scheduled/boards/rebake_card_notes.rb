# frozen_string_literal: true

module Jobs
  module Boards
    class RebakeCardNotes < ::Jobs::Scheduled
      every 15.minutes

      BATCH_SIZE = 250

      def execute(args)
        return unless SiteSetting.boards_enabled?

        ::Boards::Card
          .where.not(notes: [nil, ""])
          .where("baked_version IS NULL OR baked_version < ?", ::Boards::Card::BAKED_VERSION)
          .order(updated_at: :desc, id: :desc)
          .limit(BATCH_SIZE)
          .includes(:notes_author)
          .each do |card|
            rebake(card)
          rescue StandardError => error
            Discourse.handle_job_exception(
              error,
              error_context(args, "Rebaking board card notes", card_id: card.id),
            )
          end
      end

      private

      def rebake(card)
        unchanged_card =
          ::Boards::Card.where(
            id: card.id,
            notes: card.notes,
            notes_author_id: card.notes_author_id,
            cooked_notes: card.cooked_notes,
            baked_version: card.baked_version,
          )

        card.cook_notes
        if card.cooked_notes.present? && card.notes_preview_allowed?
          processor = ::Boards::CardNotesProcessor.new(card)
          processor.run!
          card.cooked_notes = processor.html if processor.dirty?
        end

        unchanged_card.update_all(
          cooked_notes: card.cooked_notes,
          baked_version: card.baked_version,
        )
      end
    end
  end
end
