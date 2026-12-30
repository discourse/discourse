# frozen_string_literal: true

module Boards
  class CreateCard
    include Service::Base
    include BoardWriteLock

    options do
      attribute :constraint_fix
      attribute :skip_workflows, :boolean, default: false
      attribute :publish_evictions, :boolean, default: true
    end

    params do
      attribute :board_id, :integer
      attribute :column_id, :integer
      attribute :topic_id, :integer
      attribute :title, :string
      attribute :notes, :string
      attribute :after_card_id, :integer
      attribute :assigned_to_name, :string
      attribute :attachment_upload_ids, :array
      attribute :tag_ids, :array
      attribute :tag_names, :array

      validates :board_id, presence: true
      validates :column_id, presence: true
      validates :notes, length: { maximum: ::Boards::Card::MAX_NOTES_LENGTH }, allow_nil: true

      validate do
        if topic_id.present? && attachment_upload_ids.present?
          errors.add(:base, I18n.t("boards.errors.attachments_require_floater"))
        end
      end
    end

    model :board
    policy :can_write

    transaction(requires_new: true) do
      step :lock_board
      policy :can_write
      model :column
      step :create_card
      step :create_card_history
    end

    private

    def fetch_board(params:)
      Board.find_by(id: params.board_id)
    end

    def can_write(board:, guardian:)
      guardian.can_write_board?(board)
    end

    def fetch_column(board:, params:)
      board.columns.find_by(id: params.column_id)
    end

    def create_card(board:, column:, params:, guardian:, options:)
      context[:card] = if params.topic_id.present?
        card = build_topic_card(column, params, guardian, options:)
        TopicSync.ensure_placement!(
          card:,
          column:,
          guardian:,
          publish_evictions: options.publish_evictions,
        )
        card
      else
        build_floater_card(board, column, params, guardian)
      end
    end

    def create_card_history(card:, guardian:)
      CardHistory.create!(
        card:,
        acting_user: guardian.user,
        action: CardHistory.actions[:card_created],
        board_id: card.board_id,
      )
    end

    def build_topic_card(column, params, guardian, options:)
      topic = Topic.find_by(id: params.topic_id)
      raise Discourse::NotFound unless guardian.can_discover_topic?(topic)
      if Category.exists?(topic_id: topic.id)
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.category_definition_topic"))
      end

      constraint_fix = options.constraint_fix.presence || context[:constraint_fix]
      changes = ColumnTopicChanges.new(topic:, column:, guardian:, constraint_fix:)
      card =
        CardOrdering.place_topic_card!(
          topic:,
          column:,
          acting_user: guardian.user,
          after_card_id: params.after_card_id,
        )
      TopicMutator.apply!(
        topic:,
        column:,
        guardian:,
        changes:,
        skip_workflows: options.skip_workflows,
      )
      card
    end

    def build_floater_card(board, column, params, guardian)
      tag_ids = resolve_all_tag_ids(params.tag_ids, params.tag_names, guardian)
      card =
        board.cards.build(
          card_type: :floater,
          title: params.title,
          notes: params.notes,
          notes_editor_id: guardian.user.id,
          tag_ids:,
          assigned_to: resolve_assignee(params.assigned_to_name, guardian),
          created_by_id: guardian.user.id,
          updated_by_id: guardian.user.id,
        )

      LooseCardTagMutator.apply_to_card!(card:, column:)
      CardOrdering.append_to_column!(card, column)
      card.save!
      card.update_attachments!(user: guardian.user, add: params.attachment_upload_ids)
      card
    end

    def resolve_assignee(name, guardian)
      return nil if name.blank?

      unless guardian.can_assign?
        raise Discourse::InvalidAccess.new(I18n.t("boards.errors.cannot_assign"))
      end

      user = User.find_by_username(name)
      return user if user&.active

      group = Group.find_by(name: name)
      return group if group && guardian.can_see_group?(group)

      raise Discourse::InvalidParameters.new(I18n.t("boards.errors.invalid_assignee", name: name))
    end

    def resolve_all_tag_ids(tag_ids, tag_names, guardian)
      ids = Card.normalize_visible_tag_ids!(tag_ids, guardian)
      names = Array(tag_names).compact_blank
      if names.present?
        tags = DiscourseTagging.find_or_create_tags!(names, guardian)
        ids = Card.normalize_visible_tag_ids!(ids + tags.map(&:id), guardian)
      end
      ids
    end
  end
end
