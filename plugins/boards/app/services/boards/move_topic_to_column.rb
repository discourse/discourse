# frozen_string_literal: true

module Boards
  class MoveTopicToColumn
    include Service::Base
    include BoardWriteLock

    params do
      attribute :board_id, :integer
      attribute :topic_id, :integer
      attribute :to_column_id, :integer
      attribute :after_card_id, :integer
      attribute :client_id, :string

      validates :board_id, presence: true
      validates :topic_id, presence: true
      validates :to_column_id, presence: true
    end

    model :board
    policy :can_write

    transaction(requires_new: true) do
      step :lock_board
      policy :can_write
      model :topic
      policy :can_see_topic
      model :column
      model :changes
      policy :topic_matches_constraints
      step :apply_topic_mutations
      model :card, :place_topic_card
      step :ensure_topic_placement
    end

    only_if(:card_newly_created) { step :publish_card_created }
    only_if(:card_repositioned) { step :publish_card_moved }

    private

    def fetch_board(params:)
      Board.find_by(id: params.board_id)
    end

    def can_write(board:, guardian:)
      guardian.can_write_board?(board)
    end

    def fetch_topic(params:)
      Topic.find_by(id: params.topic_id)
    end

    def can_see_topic(topic:, guardian:)
      guardian.can_discover_topic?(topic)
    end

    def fetch_column(board:, params:)
      board.columns.find_by(id: params.to_column_id)
    end

    def fetch_changes(topic:, column:, guardian:)
      ColumnTopicChanges.new(topic:, column:, guardian:)
    end

    def topic_matches_constraints(board:, changes:)
      board.matches_constraints?(changes)
    end

    def apply_topic_mutations(topic:, column:, guardian:, changes:)
      TopicMutator.apply!(topic:, column:, guardian:, changes:)
    end

    def place_topic_card(topic:, column:, params:, guardian:)
      CardOrdering.place_topic_card!(
        topic:,
        column:,
        acting_user: guardian.user,
        after_card_id: params.after_card_id,
      )
    end

    def ensure_topic_placement(card:, column:, guardian:)
      TopicSync.ensure_placement!(card:, column:, guardian:)
    end

    def card_newly_created(card:)
      card.previously_new_record?
    end

    def card_repositioned(card:)
      !card.previously_new_record?
    end

    def publish_card_created(board:, card:, params:)
      payload = CardSerializer.new(card, root: false).as_json
      Publisher.publish_card_created!(board, payload, client_id: params.client_id)
    end

    def publish_card_moved(board:, card:, params:, guardian:)
      payload = CardSerializer.new(card, root: false).as_json
      Publisher.publish_card_moved!(
        board,
        payload,
        acting_user: guardian.user,
        client_id: params.client_id,
      )
    end
  end
end
