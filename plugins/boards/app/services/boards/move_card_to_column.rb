# frozen_string_literal: true

module Boards
  class MoveCardToColumn
    include Service::Base
    include BoardWriteLock

    options { attribute :skip_workflows, :boolean, default: false }

    params do
      attribute :board_id, :integer
      attribute :column_id, :integer
      attribute :card_id, :integer
      attribute :topic_id, :integer
      attribute :constraint_fix, :boolean, default: false

      validates :board_id, :column_id, presence: true
      validate :positive_ids, :single_source

      private

      def positive_ids
        # Integer attributes coerce values like "3x" and 3.5 to valid record IDs.
        raw_attributes
          .slice("board_id", "column_id", "card_id", "topic_id")
          .each do |name, value|
            next if value.nil? || value == ""

            id = Integer(value.to_s, 10, exception: false)
            errors.add(name, :invalid) unless id&.positive?
          end
      end

      def single_source
        if card_id.present? == topic_id.present?
          errors.add(:base, I18n.t("boards.errors.move_card_source_required"))
        end
      end
    end

    model :board
    policy :can_write_board

    try Discourse::InvalidAccess,
        Discourse::NotFound,
        Discourse::InvalidParameters,
        ActiveRecord::RecordNotFound do
      transaction(requires_new: true) do
        step :lock_board
        policy :can_write_board
        model :column
        model :requested_card, optional: true
        model :topic, optional: true
        policy :can_discover_topic
        model :source_card, :resolve_source_card, optional: true
        only_if(:tagged_topic?) { step :verify_column_visibility }
        model :constraint_fix, :select_constraint_fix, optional: true
        policy :can_fix_constraints
        only_if(:changing_column?) { step :place_card }
        only_if(:same_column?) { step :reconcile_card }
      end
    end

    only_if(:placement_changed?) { step :publish_placement }

    private

    def fetch_board(params:, guardian:)
      board = Board.find_by(id: params.board_id)
      board if board && guardian.can_read_board?(board)
    end

    def can_write_board(board:, guardian:)
      guardian.authenticated? && guardian.can_write_board?(board)
    end

    def fetch_column(board:, params:)
      board.columns.find_by(id: params.column_id)
    end

    def fetch_requested_card(board:, params:)
      board.cards.find(params.card_id) if params.card_id
    end

    def fetch_topic(params:, requested_card:)
      return if requested_card&.floater?

      Topic.listable_topics.find(requested_card&.topic_id || params.topic_id)
    end

    def can_discover_topic(topic:, guardian:)
      !topic || guardian.can_discover_topic?(topic)
    end

    def resolve_source_card(board:, column:, requested_card:, topic:)
      return requested_card if requested_card

      matches =
        board.cards.where(topic:).in_order_of(:column_id, [column.id], filter: false).limit(2).to_a
      if matches.many? && matches.first.column_id != column.id
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.ambiguous_topic_card"))
      end
      matches.first
    end

    def tagged_topic?(column:, topic:)
      column.tag_id && topic
    end

    def verify_column_visibility(column:, topic:)
      fail!(I18n.t("boards.errors.unlisted_topic_in_tagged_column")) unless topic.visible?
      unless SiteSetting.tagging_enabled || column.matches_topic?(topic)
        fail!(I18n.t("boards.errors.column_tags_not_applied"))
      end
    end

    def select_constraint_fix(params:, column:, topic:, guardian:)
      return {} unless params.constraint_fix && topic

      Action::SelectColumnConstraintFix.call(topic:, column:, guardian:)
    end

    def can_fix_constraints(constraint_fix:)
      !constraint_fix.nil?
    end

    def changing_column?(source_card:, column:)
      !same_column?(source_card:, column:)
    end

    def place_card(params:, source_card:, guardian:, constraint_fix:, options:)
      destination = params.slice(:board_id, :column_id)
      # The placement publishes a single board refresh, including any evictions.
      move_options = {
        constraint_fix:,
        skip_workflows: options.skip_workflows,
        publish_evictions: false,
      }
      if source_card
        destination[:id] = source_card.id
        result = UpdateCard.call(guardian:, params: destination, options: move_options)
      else
        destination[:topic_id] = params.topic_id
        result = CreateCard.call(guardian:, params: destination, options: move_options)
      end
      fail!(I18n.t("boards.errors.move_card_failed")) unless result.success?

      context[:card] = result[:card]
      context[:changed] = true
    end

    def same_column?(source_card:, column:)
      source_card&.column_id == column.id
    end

    # Replaying a move shouldn't change the card's position or reapply the column's status.
    def reconcile_card(source_card:, topic:, column:, guardian:, constraint_fix:, options:, params:)
      context[:card] = source_card
      if source_card.floater?
        LooseCardTagMutator.apply_to_card!(card: source_card, column:)
        changed = source_card.tag_ids_changed?
        source_card.update!(updated_by_id: guardian.user.id) if changed
      else
        changes =
          ColumnTopicChanges.new(
            topic:,
            column:,
            guardian:,
            constraint_fix:,
            apply_category: params.constraint_fix,
          )
        changed =
          TopicMutator.new(
            topic:,
            column:,
            guardian:,
            changes:,
            skip_workflows: options.skip_workflows,
          ).reconcile!
        TopicSync.ensure_placement!(
          card: source_card,
          column:,
          guardian:,
          prune: changed,
          publish_evictions: false,
        )
      end
      context[:changed] = changed
    end

    def placement_changed?(changed:)
      changed
    end

    def publish_placement(card:, source_card:, guardian:)
      Publisher.publish_placement_after_commit(
        board_id: card.board_id,
        column_id: card.column_id,
        card_id: card.id,
        previous_column_id: source_card&.column_id,
        acting_user: guardian.user,
      )
    end
  end
end
