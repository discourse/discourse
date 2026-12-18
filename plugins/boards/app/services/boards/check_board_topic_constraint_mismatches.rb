# frozen_string_literal: true

module Boards
  class CheckBoardTopicConstraintMismatches
    include Service::Base

    params do
      attribute :id, :integer
      attribute :topic_id, :integer
      attribute :target_column_id, :integer

      validates :id, presence: true
      validates :topic_id, presence: true
      validates :target_column_id, presence: true
    end

    model :board
    policy :can_edit_board
    model :topic
    policy :can_view_topic
    model :target_column
    model :changes
    model :categories_needed, optional: true
    model :tags_needed, optional: true

    private

    def fetch_board(params:)
      Board.find_by(id: params.id)
    end

    def can_edit_board(board:, guardian:)
      guardian.can_write_board?(board)
    end

    def fetch_topic(params:)
      Topic.find_by(id: params.topic_id)
    end

    def can_view_topic(topic:, guardian:)
      guardian.can_see?(topic)
    end

    def fetch_target_column(params:, board:)
      board.columns.find_by(id: params.target_column_id)
    end

    def fetch_changes(topic:, target_column:, guardian:)
      ColumnTopicChanges.new(topic:, column: target_column, guardian:)
    end

    def fetch_categories_needed(changes:, board:)
      board.matches_category?(changes) ? [] : board.category_ids
    end

    def fetch_tags_needed(changes:, board:, guardian:)
      return [] if board.matches_tags?(changes)

      Tag.visible(guardian).where(id: board.tag_ids).order(:name).pluck(:name)
    end
  end
end
