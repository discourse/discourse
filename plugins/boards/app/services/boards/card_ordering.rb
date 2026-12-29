# frozen_string_literal: true

module Boards
  class CardOrdering
    GAP_SIZE = 65_536

    # The caller holds the board lock so sync and manual placements see the same card.
    def self.place_topic_card!(topic:, column:, acting_user:, after_card_id:)
      card = column.board.cards.find_or_initialize_by(topic_id: topic.id, column:)
      card.created_by_id ||= acting_user.id
      card.updated_by_id = acting_user.id

      if card.new_record? && after_card_id.blank?
        append_to_column!(card, column)
        card.save!
      else
        place_card!(card, column:, after_card_id:)
      end
      card
    end

    def self.place_card!(card, column:, after_card_id: nil, position_first: false)
      if same_column_recency_reorder?(card, column, after_card_id, position_first)
        raise_recency_reorder_error!
      end

      if column.recency? && !card.new_record? && card.column_id == column.id
        card.save!
        return card
      end

      card.transaction do
        scope = card.board.cards.with_column.where(column_id: column.id).where.not(id: card.id)

        position =
          if column.recency?
            insert_at_beginning(scope)
          else
            compute_position(scope, after_card_id:, position_first:)
          end

        if position.nil?
          rebalance_column!(card.board, column)
          position = compute_position(scope, after_card_id:, position_first:)
        end

        stamp_column_changed_at!(card, column)
        card.column_id = column.id
        card.position = position
        card.save!
      end
    end

    def self.append_to_column!(card, column)
      scope = card.board.cards.with_column.where(column_id: column.id)
      next_position =
        if column.recency?
          insert_at_beginning(scope)
        else
          scope.maximum(:position).to_i + GAP_SIZE
        end

      stamp_column_changed_at!(card, column)
      card.column_id = column.id
      card.position = next_position
      card
    end

    def self.compute_position(scope, after_card_id:, position_first:)
      if after_card_id.present?
        insert_after_card(scope, after_card_id)
      elsif position_first
        insert_at_beginning(scope)
      else
        insert_at_end(scope)
      end
    end
    private_class_method :compute_position

    def self.same_column_recency_reorder?(card, column, after_card_id, position_first)
      column.recency? && !card.new_record? && card.column_id == column.id &&
        (after_card_id.present? || position_first)
    end
    private_class_method :same_column_recency_reorder?

    def self.raise_recency_reorder_error!
      raise Discourse::InvalidParameters.new(I18n.t("boards.errors.cannot_reorder_recency_column"))
    end
    private_class_method :raise_recency_reorder_error!

    def self.stamp_column_changed_at!(card, column)
      return unless card.new_record? || card.column_id != column.id || card.column_changed_at.blank?

      card.column_changed_at = Time.current
    end
    private_class_method :stamp_column_changed_at!

    def self.insert_after_card(scope, after_card_id)
      anchor = scope.find_by(id: after_card_id)
      return insert_at_end(scope) if anchor.nil?

      neighbor =
        scope
          .where(
            "position > :pos OR (position = :pos AND id > :id)",
            pos: anchor.position,
            id: anchor.id,
          )
          .order(:position, :id)
          .pick(:position)

      if neighbor.nil?
        anchor.position + GAP_SIZE
      else
        gap = neighbor - anchor.position
        return nil if gap <= 1
        anchor.position + gap / 2
      end
    end
    private_class_method :insert_after_card

    def self.insert_at_beginning(scope)
      first_pos = scope.order(:position, :id).pick(:position)
      return 0 if first_pos.nil?
      first_pos - GAP_SIZE
    end
    private_class_method :insert_at_beginning

    def self.insert_at_end(scope)
      max_pos = scope.maximum(:position)
      return 0 if max_pos.nil?
      max_pos + GAP_SIZE
    end
    private_class_method :insert_at_end

    def self.rebalance_column!(board, column)
      card_ids =
        board.cards.with_column.where(column_id: column.id).order(:position, :id).pluck(:id)

      return if card_ids.empty?

      whens = card_ids.map.with_index { |id, i| "WHEN #{id} THEN #{i * GAP_SIZE}" }.join(" ")

      Card.where(id: card_ids).update_all("position = CASE id #{whens} END")
    end
    private_class_method :rebalance_column!
  end
end
