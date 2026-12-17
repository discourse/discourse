# frozen_string_literal: true

module Boards
  class MoveCardToColumn
    include Service::Base

    options { attribute :skip_workflows, :boolean, default: false }

    params do
      attribute :board_id, :integer
      attribute :column_id, :integer
      attribute :card_id, :integer
      attribute :topic_id, :integer
      attribute :constraint_fix, :boolean, default: false

      validates :board_id, :column_id, presence: true
      validate :validate_ids
      validate :validate_source

      private

      def validate_ids
        raw_attributes
          .slice("board_id", "column_id", "card_id", "topic_id")
          .each do |name, value|
            next if value.nil? || value == ""

            if (value.is_a?(Integer) || value.is_a?(String)) &&
                 Integer(value.to_s, 10, exception: false)&.positive?
              next
            end

            errors.add(name, :invalid)
          end
      end

      def validate_source
        if card_id.present? == topic_id.present?
          errors.add(:base, I18n.t("boards.errors.move_card_source_required"))
        end
      end
    end

    class Source < Service::ActionBase
      option :column
      option :params
      option :guardian

      def call
        cards = column.board.cards
        if params.card_id
          card = cards.find(params.card_id)
          return { card:, topic: nil } if card.floater?

          return { card:, topic: discoverable_topic!(card.topic) }
        end

        topic = discoverable_topic!(Topic.find_by(id: params.topic_id))
        { card: select_topic_card(cards.where(topic:)), topic: }
      end

      private

      def discoverable_topic!(topic)
        if !topic || topic.trashed? || topic.private_message? ||
             !guardian.can_discover_topic?(topic)
          raise Discourse::NotFound
        end
        topic
      end

      def select_topic_card(cards)
        destination_card = cards.find_by(column:)
        return destination_card if destination_card

        matches = cards.limit(2).to_a
        if matches.size > 1
          raise Discourse::InvalidParameters.new(I18n.t("boards.errors.ambiguous_topic_card"))
        end
        matches.first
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
        model :source
        only_if(:tagged_topic?) { step :verify_column_visibility }
        model :constraint_fix, optional: true
        model :card, :place_card
        only_if(:same_column?) { step :reconcile_card }
        only_if(:topic_card?) { step :verify_placement }
      end
    end

    only_if(:placement_changed?) { step :publish_placement }

    private

    def fetch_board(params:, guardian:)
      board = Board.find_by(id: params.board_id)
      board if board && guardian.can_read_board?(board)
    end

    def can_write_board(board:, guardian:)
      guardian.authenticated? && !guardian.is_silenced? && !board.archived? &&
        Board.with_any_acl_permissions(guardian, %w[edit manage]).exists?(board.id)
    end

    def lock_board(board:)
      board.lock_for_card_changes!
    end

    def fetch_column(board:, params:)
      board.columns.find_by(id: params.column_id)
    end

    def fetch_source(column:, params:, guardian:)
      Source.call(column:, params:, guardian:)
    end

    def tagged_topic?(column:, source:)
      column.tag_id && source[:topic]
    end

    def verify_column_visibility(column:, source:)
      fail!(I18n.t("boards.errors.unlisted_topic_in_tagged_column")) unless source[:topic].visible?
      unless SiteSetting.tagging_enabled || source[:topic].tag_ids.include?(column.tag_id)
        fail!(I18n.t("boards.errors.column_tags_not_applied"))
      end
    end

    def fetch_constraint_fix(params:, column:, source:, guardian:)
      if params.constraint_fix && source[:topic]
        Action::SelectColumnConstraintFix.call(topic: source[:topic], column:, guardian:)
      end
    end

    def same_column?(source:, column:)
      source[:card]&.column_id == column.id
    end

    def place_card(source:, column:, guardian:, constraint_fix:, options:)
      return source[:card] if same_column?(source:, column:)

      params = { board_id: column.board_id, column_id: column.id }
      # The placement publishes a single board refresh, including any evictions.
      move_options = {
        constraint_fix:,
        skip_workflows: options.skip_workflows,
        publish_evictions: false,
      }
      result =
        if source[:card]
          UpdateCard.call(
            guardian:,
            params: params.merge(id: source[:card].id),
            options: move_options,
          )
        else
          CreateCard.call(
            guardian:,
            params: params.merge(topic_id: source[:topic].id),
            options: move_options,
          )
        end
      context[:changed] = true
      result[:card] if result.success?
    end

    # Replaying a move shouldn't change the card's position or reapply the column's status.
    def reconcile_card(card:, column:, guardian:, constraint_fix:, options:)
      if card.floater?
        LooseCardTagMutator.apply_to_card!(card:, column:)
        context[:changed] = card.tag_ids_changed?
        card.update!(updated_by_id: guardian.user.id) if card.tag_ids_changed?
      else
        topic = card.topic
        changes =
          ColumnTopicChanges.new(
            topic:,
            column:,
            guardian:,
            constraint_fix:,
            apply_category: !constraint_fix.nil?,
          )
        original = [topic.category_id, topic.tag_ids.sort]
        TopicMutator.new(
          topic:,
          column:,
          guardian:,
          changes:,
          skip_workflows: options.skip_workflows,
        ).reconcile!
        context[:changed] = original != [topic.reload.category_id, topic.tag_ids.sort]
      end
    end

    def topic_card?(card:)
      card.topic_id.present?
    end

    def verify_placement(card:, column:, source:, guardian:, changed:)
      card.reload
      raise Discourse::NotFound unless guardian.can_discover_topic?(card.topic)

      if column.tag_id && changed
        # New and moved cards have already been checked by CreateCard or UpdateCard.
        if same_column?(source:, column:)
          TopicSync.enforce_column_retention!(card:, column:, publish_update: false)
        end
      elsif !TopicSync.retains_card?(card)
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.topic_does_not_match_constraints"),
              )
      end
    end

    def placement_changed?(changed:)
      changed
    end

    def publish_placement(card:, source:, guardian:)
      Publisher.publish_placement_after_commit(
        board_id: card.board_id,
        column_id: card.column_id,
        card_id: card.id,
        previous_column_id: source[:card]&.column_id,
        acting_user: guardian.user,
      )
    end
  end
end
