# frozen_string_literal: true

module Boards
  class MoveCardToColumn
    include Service::Base

    params do
      attribute :board_id, :integer
      attribute :column_id, :integer
      attribute :topic_id, :integer
      attribute :card_id, :integer
      attribute :constraint_fix, :boolean, default: false

      validates :board_id, :column_id, presence: true
      validate :positive_ids, :single_source

      def by_card_id?
        card_id.present?
      end

      private

      def positive_ids
        raw_attributes
          .slice("board_id", "column_id", "topic_id", "card_id")
          .each do |name, value|
            next if value.nil? || value == ""

            id = Integer(value.to_s, 10, exception: false)
            errors.add(name, :invalid) unless id&.positive?
          end
      end

      def single_source
        if topic_id.present? == card_id.present?
          errors.add(:base, I18n.t("boards.errors.move_card_source_required"))
        end
      end
    end

    model :board
    policy :can_write_board

    try Discourse::InvalidAccess,
        Discourse::InvalidParameters,
        Discourse::NotFound,
        ActiveRecord::RecordNotFound do
      transaction(requires_new: true) do
        step :lock_board
        policy :can_write_board
        model :column
        model :requested_card, optional: true
        model :topic, optional: true
        policy :can_see_topic
        step :verify_column_visibility
        model :source_card, :resolve_source_card, optional: true
        step :capture_original_placement

        model :constraint_fix, :select_constraint_fix, optional: true
        policy :can_fix_constraints

        model :card, :place_card
        only_if(:reconcile_loose_card_tags?) { step :apply_column_tags_to_loose_card }
        only_if(:topic_card?) do
          step :refresh_topic_placement
          only_if(:reconcile_topic_placement?) { step :apply_topic_placement }
          policy :can_see_topic
          step :verify_column_tags
          step :verify_board_constraints
          step :verify_column_retention
          step :prune_destination
        end
        step :record_placement_change
      end
    end

    only_if(:card_created?) { step :publish_card_created }
    only_if(:card_moved?) { step :publish_card_moved }
    only_if(:card_updated_in_place?) { step :publish_card_updated }
    only_if(:topic_placement_changed?) { step :publish_topic_memberships_changed }

    private

    def fetch_board(params:, guardian:)
      board = Board.find_by(id: params.board_id)
      board if board && guardian.can_read_board?(board)
    end

    def can_write_board(board:, guardian:)
      guardian.authenticated? && guardian.can_write_board?(board)
    end

    def lock_board(board:)
      board.lock!(Board::CARD_CHANGE_LOCK)
    end

    def fetch_column(board:, params:)
      board.columns.find_by(id: params.column_id)
    end

    def fetch_requested_card(board:, params:)
      board.cards.find(params.card_id) if params.by_card_id?
    end

    def fetch_topic(params:, requested_card:)
      params.by_card_id? ? requested_card.topic : Topic.find_by(id: params.topic_id)
    end

    def can_see_topic(requested_card:, topic:, guardian:)
      return true if requested_card&.floater?
      return false if topic.blank? || topic.trashed? || topic.private_message?

      guardian.can_discover_topic?(topic)
    end

    def verify_column_visibility(topic:, column:)
      if topic && !TopicSync.topic_visibility_allows_column?(topic, column_tag_id: column.tag_id)
        fail!(I18n.t("boards.errors.unlisted_topic_in_tagged_column"))
      end
    end

    def resolve_source_card(board:, column:, requested_card:, topic:)
      if requested_card
        requested_card
      else
        cards = board.cards.where(topic:)
        destination_card = cards.find_by(column:)
        if destination_card
          destination_card
        else
          matches = cards.limit(2).to_a
          if matches.size > 1
            raise Discourse::InvalidParameters.new(I18n.t("boards.errors.ambiguous_topic_card"))
          end
          matches.first
        end
      end
    end

    def capture_original_placement(source_card:, topic:)
      context[:original_category_id] = topic&.category_id
      context[:original_tag_ids] = (topic || source_card).tag_ids.sort
    end

    def select_constraint_fix(board:, column:, topic:, guardian:, params:)
      if params.constraint_fix && topic.present?
        mismatches =
          CheckBoardTopicConstraintMismatches.call(
            guardian:,
            params: {
              id: board.id,
              topic_id: topic.id,
              target_column_id: column.id,
            },
          )
        unless mismatches.success?
          raise Discourse::InvalidParameters.new(
                  I18n.t("boards.errors.topic_does_not_match_constraints"),
                )
        end

        Action::SelectColumnConstraintFix.call(
          topic:,
          column:,
          guardian:,
          categories_needed: mismatches[:categories_needed],
          tags_needed: mismatches[:tags_needed],
        )
      else
        {}
      end
    end

    def can_fix_constraints(constraint_fix:)
      !constraint_fix.nil?
    end

    def place_card(board:, column:, source_card:, topic:, guardian:, constraint_fix:)
      if source_card&.column_id == column.id
        source_card
      else
        params = { board_id: board.id, column_id: column.id }
        category_id = constraint_fix["category_id"]
        category_id ||= column.move_to_category_id if topic &&
          topic.category_id != column.move_to_category_id
        # Repairing the topic after placement lets topic sync keep the moved card.
        options = {
          topic_category_id: category_id,
          topic_tag_ids_to_add: constraint_fix.fetch("tag_ids", []),
          enforce_column_mutations: true,
          verify_topic_placement: false,
          skip_workflows: true,
        }
        result =
          if source_card
            UpdateCard.call(guardian:, params: params.merge(id: source_card.id), options:)
          else
            CreateCard.call(guardian:, params: params.merge(topic_id: topic.id), options:)
          end
        result[:card] if result.success?
      end
    end

    def refresh_topic_placement(topic:)
      topic.reload
    end

    def reconcile_topic_placement?(source_card:, card:, topic:, column:, constraint_fix:, params:)
      return if source_card && source_card.column_id != card.column_id

      category_id = constraint_fix["category_id"] || column.move_to_category_id
      return true if params.constraint_fix && category_id && category_id != topic.category_id

      resolved_tag_ids =
        ColumnTagResolver.resolve_topic_tag_ids(
          topic:,
          column:,
          tag_ids_to_add: constraint_fix.fetch("tag_ids", []),
        )
      resolved_tag_ids.sort != topic.tag_ids.sort
    end

    def apply_topic_placement(topic:, column:, guardian:, constraint_fix:, params:)
      if params.constraint_fix
        category_changed =
          TopicMutator.apply_category_and_tags!(
            topic:,
            column:,
            guardian:,
            category_id: constraint_fix["category_id"],
            tag_ids_to_add: constraint_fix.fetch("tag_ids", []),
            skip_workflows: true,
          )
        if category_changed
          TopicMutator.apply_assignment!(
            topic:,
            column:,
            guardian:,
            category_changed:,
            enforce_assignment: true,
          )
        end
      else
        TopicMutator.move_topic_tags(topic, column, guardian)
      end
    end

    def reconcile_loose_card_tags?(source_card:, card:)
      card.floater? && source_card.column_id == card.column_id
    end

    def apply_column_tags_to_loose_card(card:, column:, guardian:)
      LooseCardTagMutator.apply_to_card!(card:, column:)
      card.update!(updated_by_id: guardian.user.id) if card.tag_ids_changed?
    end

    def topic_card?(topic:)
      topic.present?
    end

    def verify_column_tags(topic:, column:)
      resolved_tag_ids = ColumnTagResolver.resolve_topic_tag_ids(topic:, column:)
      if resolved_tag_ids.sort != topic.tag_ids.sort
        fail!(I18n.t("boards.errors.column_tags_not_applied"))
      end
    end

    def verify_board_constraints(topic:, board:)
      if board.has_constraints? && !board.topic_matches?(topic)
        fail!(I18n.t("boards.errors.topic_does_not_match_constraints"))
      end
    end

    def verify_column_retention(topic:, column:)
      unless TopicSync.retains_topic_in_column?(topic:, column:)
        fail!(TopicSync.placement_error(column))
      end
    end

    def prune_destination(card:, column:, source_card:)
      if source_card.blank? || source_card.column_id != card.column_id
        TopicSync.prune_tagged_column(column, publish_update: false)
      end
    end

    def record_placement_change(
      card:,
      source_card:,
      topic:,
      original_category_id:,
      original_tag_ids:
    )
      card.reload
      context[:changed] = source_card&.column_id != card.column_id ||
        original_category_id != topic&.category_id ||
        original_tag_ids != (topic || card).tag_ids.sort
    end

    def card_created?(source_card:)
      source_card.nil?
    end

    def card_moved?(source_card:, card:)
      source_card.present? && source_card.column_id != card.column_id
    end

    def card_updated_in_place?(source_card:, card:, changed:)
      changed && source_card&.column_id == card.column_id
    end

    def topic_placement_changed?(topic:, changed:)
      changed && topic.present?
    end

    def publish_card_created(board:, card:)
      Publisher.after_card_commit(card) do |committed_card|
        Publisher.publish_card_created!(
          board,
          CardSerializer.new(committed_card, root: false).as_json,
          client_id: nil,
        )
      end
    end

    def publish_card_moved(board:, card:, source_card:, guardian:)
      Publisher.after_card_commit(card) do |committed_card|
        Publisher.publish_card_moved!(
          board,
          CardSerializer.new(committed_card, root: false).as_json,
          source_card.column_id,
          acting_user: guardian.user,
          client_id: nil,
        )
      end
    end

    def publish_card_updated(board:, card:)
      Publisher.after_card_commit(card) do |committed_card|
        Publisher.publish_card_updated!(
          board,
          CardSerializer.new(committed_card, root: false).as_json,
          client_id: nil,
        )
      end
    end

    def publish_topic_memberships_changed(topic:)
      Publisher.after_commit do
        committed_topic = Topic.find_by(id: topic.id)
        if committed_topic
          Publisher.publish_topic_memberships_changed!(
            committed_topic,
            client_id: nil,
            refresh_stream: true,
          )
        end
      end
    end
  end
end
