# frozen_string_literal: true

module Boards
  class TopicSync
    MAX_CARDS_PER_COLUMN = 200

    class << self
      def backfill_board(board)
        return unless SiteSetting.boards_enabled?
        return unless Board.open.exists?(board.id)

        # Opening an up-to-date board shouldn't block writers. Recompute under the
        # lock if anything needs to change, since a card might have moved.
        return if placement_plan([board.id]).values.all?(&:empty?)

        Card.transaction do
          ids = lock_boards(Board.open.where(id: board.id))
          execute_sync_changes(ids) if ids.any?
        end
      end

      def sync_topic(topic)
        return unless SiteSetting.boards_enabled? && topic&.persisted?

        with_topic_sync_retry do
          Card.transaction(requires_new: true) do
            ids = lock_boards(boards_to_sync(topic.id))
            execute_sync_changes(ids, topic_id: topic.id) if ids.any?
          end
        end
      end

      def remove_topic(topic_id)
        return unless SiteSetting.boards_enabled?

        Card.transaction do
          cards = Card.where(topic_id:)
          ids = lock_boards(Board.open.where(id: cards.select(:board_id)))
          next if ids.empty?

          cards.where(board_id: ids).delete_all
          Publisher.publish_board_updates_after_commit(ids)
        end
      end

      def retains_topic_in_column?(topic:, column:)
        if column.tag_id
          return(
            tagged_placements(Column.where(id: column.id)).where(
              "retained.topic_id = ?",
              topic.id,
            ).exists?
          )
        end

        board = column.board
        eligible = manual_topics.where(id: topic.id)
        return false unless Board.where(id: board.id).where(eligible.arel.exists).exists?
        return true if board.has_constraints?

        tagged_placements(board.columns).where("retained.topic_id = ?", topic.id).none?
      end

      def ensure_topic_retained_in_column!(topic:, column:)
        return if retains_topic_in_column?(topic:, column:)

        raise Discourse::InvalidParameters.new(placement_error(column))
      end

      def placement_error(column)
        if column.tag_id
          I18n.t("boards.errors.topic_outside_column_retention_limit")
        else
          I18n.t("boards.errors.topic_does_not_match_constraints")
        end
      end

      def prune_tagged_column(column, publish_update: true)
        return unless column.tag_id

        if prune_tagged_columns([column.id]).positive? && publish_update
          Publisher.publish_board_updates_after_commit([column.board_id])
        end
      end

      private

      def lock_boards(boards)
        boards.order(:id).lock(Board::CARD_CHANGE_LOCK).pluck(:id)
      end

      def boards_to_sync(topic_id)
        constrained = Board.open.where("category_ids != '{}' OR tag_ids != '{}'")
        existing = Card.where(topic_id:).select(:board_id)
        matching = board_topics.visible.where(id: topic_id).where(matching_columns.arel.exists)
        constrained.where(id: existing).or(constrained.where(matching.arel.exists))
      end

      def matching_columns
        Column.where("discourse_kanban_columns.board_id = discourse_kanban_boards.id").where(
          tag_id: TopicTag.where("topic_tags.topic_id = topics.id").select(:tag_id),
        )
      end

      # These scopes refer to the outer board so one query can cover every
      # board affected by a topic edit.
      def board_topics
        Topic
          .listable_topics
          .where.not(id: Category.where.not(topic_id: nil).select(:topic_id))
          .where(<<~SQL)
            (discourse_kanban_boards.category_ids = '{}' OR topics.category_id = ANY(discourse_kanban_boards.category_ids))
            AND (discourse_kanban_boards.tag_ids = '{}' OR EXISTS (
              SELECT 1 FROM topic_tags
              WHERE topic_tags.topic_id = topics.id AND topic_tags.tag_id = ANY(discourse_kanban_boards.tag_ids)
            ))
          SQL
      end

      def manual_topics
        # On filtered boards a full tagged column still owns its matching topics.
        board_topics.where(<<~SQL)
          NOT topics.visible
          OR (discourse_kanban_boards.category_ids = '{}' AND discourse_kanban_boards.tag_ids = '{}')
          OR NOT EXISTS (#{matching_columns.select(:id).to_sql})
        SQL
      end

      def tagged_placements(columns)
        # Apply the per-column limit before filtering for an individual topic.
        retained =
          board_topics
            .visible
            .joins(:topic_tags)
            .where("topic_tags.tag_id = discourse_kanban_columns.tag_id")
            .order(bumped_at: :desc, id: :desc)
            .limit(MAX_CARDS_PER_COLUMN)
            .select("topics.id AS topic_id")

        columns
          .where.not(tag_id: nil)
          .joins(:board)
          .joins("CROSS JOIN LATERAL (#{retained.to_sql}) retained")
      end

      def prune_tagged_columns(column_ids)
        columns = Column.where(id: column_ids).where.not(tag_id: nil)
        retained =
          tagged_placements(columns).select("discourse_kanban_columns.id, retained.topic_id")
        Card
          .where(column_id: columns.select(:id), card_type: :topic)
          .where("(column_id, topic_id) NOT IN (#{retained.to_sql})")
          .delete_all
      end

      def placement_plan(board_ids, topic_id: nil)
        columns = Column.where(board_id: board_ids)
        cards = Card.where(board_id: board_ids, card_type: :topic).where.not(topic_id: nil)
        if topic_id
          columns = columns.where(tag_id: TopicTag.where(topic_id:).select(:tag_id))
          cards = cards.where(topic_id:)
        end

        placements = tagged_placements(columns)
        placements = placements.where("retained.topic_id = ?", topic_id) if topic_id
        missing = {}
        tagged = Set.new
        placements
          .pluck(:board_id, :id, "retained.topic_id")
          .each do |board_id, column_id, id|
            missing[[column_id, id]] = { board_id:, column_id:, topic_id: id }
            tagged << [board_id, id]
          end

        # A topic can have a card in more than one tagged column, but we
        # only keep a manual placement if there is no tagged destination.
        stale =
          cards
            .pluck(:id, :board_id, :column_id, :topic_id)
            .reject { |_, _, column_id, id| missing.delete([column_id, id]) }
        manual_candidates =
          stale.filter_map { |card_id, board_id, _, id| card_id if tagged.exclude?([board_id, id]) }
        if manual_candidates.any?
          manual_ids =
            cards
              .joins(:board, :column)
              .where(id: manual_candidates, discourse_kanban_columns: { tag_id: nil })
              .where(topic_id: manual_topics.select(:id))
              .ids
              .to_set
          stale.reject! { |card_id, _| manual_ids.include?(card_id) }
        end

        { to_create: missing.values, to_delete: stale }
      end

      def execute_sync_changes(board_ids, topic_id: nil)
        plan = placement_plan(board_ids, topic_id:)
        changed = apply_bulk_changes(board_ids, **plan)
        return if !topic_id || changed.empty?

        created_columns = plan[:to_create].pluck(:column_id)
        prune_tagged_columns(created_columns) if created_columns.any?
        Publisher.publish_board_updates_after_commit(changed)
      end

      def apply_bulk_changes(board_ids, to_create:, to_delete:)
        changed = Set.new
        # A card moved since planning must keep its identity in its new column.
        to_delete.each_slice(500) do |batch|
          pairs = batch.map { |card_id, _, column_id, _| [card_id, column_id] }
          if Card.where(%i[id column_id] => pairs).delete_all.positive?
            changed.merge(batch.map(&:second))
          end
        end
        return changed if to_create.empty?

        positions =
          Card
            .where(board_id: board_ids, column_id: to_create.pluck(:column_id))
            .group(:column_id)
            .maximum(:position)
        system_user_id = Discourse.system_user.id
        now = Time.current
        cards =
          to_create.map do |entry|
            column_id = entry.fetch(:column_id)
            positions[column_id] = (positions[column_id] || -CardOrdering::GAP_SIZE) +
              CardOrdering::GAP_SIZE
            entry.merge(
              card_type: Card.card_types[:topic],
              position: positions[column_id],
              column_changed_at: now,
              created_by_id: system_user_id,
              updated_by_id: system_user_id,
              created_at: now,
              updated_at: now,
            )
          end
        inserted =
          Card.insert_all(
            cards,
            unique_by: :idx_kanban_cards_unique_topic_per_column,
            returning: %w[board_id],
          )
        changed.merge(inserted.rows.flatten)
      end

      def with_topic_sync_retry
        retries = 0

        begin
          yield
        rescue ActiveRecord::RecordNotUnique, ActiveRecord::StatementInvalid => error
          raise unless unique_topic_card_violation?(error) && retries < 1

          retries += 1
          retry
        end
      end

      def unique_topic_card_violation?(error)
        [error, error.cause, error.cause&.cause].compact.any? do |candidate|
          candidate.message.include?("idx_kanban_cards_unique_topic_per_column") ||
            topic_card_constraint_name(candidate) == "idx_kanban_cards_unique_topic_per_column"
        end
      end

      def topic_card_constraint_name(error)
        return unless defined?(PG::Result)
        return unless error.respond_to?(:result)

        error.result&.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
      end
    end
  end
end
