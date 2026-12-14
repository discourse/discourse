# frozen_string_literal: true

module Boards
  class TopicSync
    MAX_CARDS_PER_COLUMN = 200

    def self.topic_visibility_allows_column?(topic, column_tag_id:)
      column_tag_id.blank? || topic.visible?
    end

    def self.retains_topic_in_column?(topic:, column:)
      return retains_topic_in_tagged_column?(topic:, column:) if column.tag_id.present?

      board = column.board
      return false unless catch_all_topics(board).exists?(topic.id)
      return true if board.has_constraints?

      tagged_columns = board.columns.where(tag_id: TopicTag.where(topic:).select(:tag_id))
      tagged_columns.none? do |tagged_column|
        retains_topic_in_tagged_column?(topic:, column: tagged_column)
      end
    end

    def self.retains_topic_in_tagged_column?(topic:, column:)
      retained_topics = retained_column_topics(listable_board_topics(column.board), column)
      Topic.where(id: retained_topics.select(:id)).exists?(topic.id)
    end

    def self.placement_error(column)
      if column.tag_id.present?
        I18n.t("boards.errors.topic_outside_column_retention_limit")
      else
        I18n.t("boards.errors.topic_does_not_match_constraints")
      end
    end

    def self.ensure_topic_retained_in_column!(topic:, column:)
      return if retains_topic_in_column?(topic:, column:)

      raise Discourse::InvalidParameters.new(placement_error(column))
    end

    def self.prune_tagged_column(column, publish_update: true)
      return if column.tag_id.blank?

      retained_topics = retained_column_topics(listable_board_topics(column.board), column)
      deleted =
        column
          .cards
          .where(card_type: :topic)
          .where.not(topic_id: retained_topics.select(:id))
          .delete_all
      publish_after_commit(column.board) if publish_update && deleted.positive?
    end

    def self.backfill_board(board)
      return unless SiteSetting.boards_enabled?

      current_board = Board.open.find_by(id: board.id)
      return unless current_board && placement_plan(current_board).values.any?(&:present?)

      Card.transaction do
        locked_board = Board.open.lock(Board::CARD_CHANGE_LOCK).find_by(id: board.id)
        next unless locked_board

        execute_sync_changes(locked_board)
      end
    end

    def self.sync_topic(topic)
      return unless SiteSetting.boards_enabled?
      return unless topic&.persisted?

      with_topic_sync_retry do
        Card.transaction(requires_new: true) do
          current_topic = Topic.find_by(id: topic.id)
          next unless current_topic

          boards = boards_to_sync(current_topic).order(:id).lock(Board::CARD_CHANGE_LOCK)
          boards.each { |board| execute_sync_changes(board, topic_id: current_topic.id) }
        end
      end
    end

    def self.remove_topic(topic_id)
      return unless SiteSetting.boards_enabled?

      Card.transaction do
        cards = Card.where(topic_id:)
        boards =
          Board.open.where(id: cards.select(:board_id)).order(:id).lock(Board::CARD_CHANGE_LOCK)

        boards.each do |board|
          publish_after_commit(board) if cards.where(board:).delete_all.positive?
        end
      end
    end

    def self.boards_to_sync(topic)
      constrained = Board.open.where("category_ids != '{}' OR tag_ids != '{}'")
      existing = constrained.where(id: Card.where(topic:).select(:board_id))
      matching =
        constrained.where(
          "(category_ids = '{}' OR :category_id = ANY(category_ids)) AND " \
            "(tag_ids = '{}' OR tag_ids && ARRAY[:tag_ids]::integer[])",
          category_id: topic.category_id,
          tag_ids: topic.tag_ids,
        )
      matching.or(existing)
    end
    private_class_method :boards_to_sync

    def self.execute_sync_changes(board, topic_id: nil)
      plan = placement_plan(board, topic_id:)
      changed = apply_bulk_changes(board, **plan)
      if topic_id && changed
        board
          .columns
          .where(id: plan.fetch(:to_create).pluck(:column_id))
          .each { |column| prune_tagged_column(column, publish_update: false) }
        publish_after_commit(board)
      end
    end
    private_class_method :execute_sync_changes

    def self.placement_plan(board, topic_id: nil)
      columns = board.columns.to_a
      tagged_columns, catch_all_columns = columns.partition { |column| column.tag_id.present? }
      placements = tagged_placements(board, tagged_columns, topic_id:)
      existing_cards = board.cards.where(card_type: :topic).where.not(topic_id: nil)
      existing_cards = existing_cards.where(topic_id:) if topic_id
      existing = existing_cards.pluck(:id, :topic_id, :column_id).group_by { |_, id, _| id }
      catch_all_topic_ids =
        if catch_all_columns.present?
          catch_all_topics(board).where(id: existing.keys).ids.to_set
        else
          Set.new
        end
      catch_all_column_ids = catch_all_columns.map(&:id).to_set

      to_create = []
      to_delete = []
      (placements.keys | existing.keys).each do |id|
        cards = existing.fetch(id, [])
        current_column_ids = cards.map(&:last).to_set
        tagged_column_ids = placements.fetch(id, [])
        new_column_ids = tagged_column_ids - current_column_ids.to_a
        new_column_ids.each { |column_id| to_create << { column_id:, topic_id: id } }

        valid_column_ids = tagged_column_ids
        if tagged_column_ids.empty? && catch_all_topic_ids.include?(id)
          valid_column_ids = catch_all_column_ids
        end
        cards.each do |card_id, _, column_id|
          to_delete << [card_id, column_id] if valid_column_ids.exclude?(column_id)
        end
      end

      { to_create:, to_delete: }
    end
    private_class_method :placement_plan

    def self.tagged_placements(board, columns, topic_id:)
      placements = {}
      topics = listable_board_topics(board)
      if topic_id
        incoming_tags = TopicTag.where(topic_id:).pluck(:tag_id)
        columns = columns.select { |column| incoming_tags.include?(column.tag_id) }
      end

      columns.each do |column|
        retained_topics = retained_column_topics(topics, column)
        if topic_id
          retained_topics = Topic.where(id: retained_topics.select(:id)).where(id: topic_id)
        end
        retained_topics.ids.each { |id| (placements[id] ||= []) << column.id }
      end
      placements
    end
    private_class_method :tagged_placements

    def self.catch_all_topics(board)
      topics = listable_board_topics(board)
      return topics unless board.has_constraints?

      column_tags = board.columns.where.not(tag_id: nil).select(:tag_id)
      tagged_topics =
        topics.visible.where(id: TopicTag.where(tag_id: column_tags).select(:topic_id))
      topics.where.not(id: tagged_topics.select(:id))
    end
    private_class_method :catch_all_topics

    def self.listable_board_topics(board)
      topics =
        Topic.listable_topics.where.not(id: Category.where.not(topic_id: nil).select(:topic_id))
      topics = topics.where(category_id: board.category_ids) if board.category_ids.present?
      if board.tag_ids.present?
        topics = topics.where(id: TopicTag.where(tag_id: board.tag_ids).select(:topic_id))
      end
      topics
    end
    private_class_method :listable_board_topics

    def self.retained_column_topics(topics, column)
      topics
        .visible
        .where(id: TopicTag.where(tag_id: column.tag_id).select(:topic_id))
        .order(bumped_at: :desc, id: :desc)
        .limit(MAX_CARDS_PER_COLUMN)
    end
    private_class_method :retained_column_topics

    def self.apply_bulk_changes(board, to_create:, to_delete:)
      deleted =
        to_delete
          .group_by(&:last)
          .sum do |column_id, cards|
            board.cards.where(column_id:, id: cards.map(&:first)).delete_all
          end
      return deleted.positive? if to_create.empty?

      positions = board.cards.with_column.group(:column_id).maximum(:position)
      system_user_id = Discourse.system_user.id
      now = Time.zone.now
      cards =
        to_create.map do |entry|
          column_id = entry.fetch(:column_id)
          positions[column_id] = (positions[column_id] || -CardOrdering::GAP_SIZE) +
            CardOrdering::GAP_SIZE
          entry.merge(
            board_id: board.id,
            card_type: Card.card_types[:topic],
            position: positions[column_id],
            column_changed_at: now,
            created_by_id: system_user_id,
            updated_by_id: system_user_id,
            created_at: now,
            updated_at: now,
          )
        end

      inserted = Card.insert_all(cards, unique_by: :idx_kanban_cards_unique_topic_per_column)
      deleted.positive? || inserted.rows.present?
    end
    private_class_method :apply_bulk_changes

    def self.publish_after_commit(board)
      Publisher.after_commit { Publisher.publish_board_updated!(board, client_id: nil) }
    end
    private_class_method :publish_after_commit

    def self.with_topic_sync_retry
      retries = 0

      begin
        yield
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::StatementInvalid => error
        raise unless unique_topic_card_violation?(error) && retries < 1

        retries += 1
        retry
      end
    end

    def self.unique_topic_card_violation?(error)
      [error, error.cause, error.cause&.cause].compact.any? do |candidate|
        candidate.message.include?("idx_kanban_cards_unique_topic_per_column") ||
          topic_card_constraint_name(candidate) == "idx_kanban_cards_unique_topic_per_column"
      end
    end

    def self.topic_card_constraint_name(error)
      return unless defined?(PG::Result)
      return unless error.respond_to?(:result)

      error.result&.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    end
  end
end
