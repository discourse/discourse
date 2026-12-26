# frozen_string_literal: true

module Jobs
  module Boards
    class ProcessCardNotes < ::Jobs::Base
      def execute(args)
        return unless SiteSetting.boards_enabled?

        card = ::Boards::Card.find_by(id: args[:card_id])
        return if card.blank? || card.cooked_notes.blank?

        # The editor is only vouched for the notes they saved; a newer save queues its own job.
        return if card.notes_author_id != args[:user_id]
        return if args[:notes_digest] != card.notes_digest

        # Silenced users can't post, so their notes don't get the previews a post would.
        editor = User.find_by(id: args[:user_id])
        return if editor.blank? || editor.silenced?

        processor = ::Boards::CardNotesProcessor.new(card)
        processor.run!
        return unless processor.dirty?

        # Skip the write if the notes were edited again while oneboxes were fetched.
        ::Boards::Card.where(
          id: card.id,
          notes: card.notes,
          notes_author_id: editor.id,
          cooked_notes: card.cooked_notes,
          baked_version: card.baked_version,
        ).update_all(cooked_notes: processor.html)
      end
    end
  end
end
