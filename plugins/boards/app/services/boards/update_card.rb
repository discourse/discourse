# frozen_string_literal: true

module Boards
  class UpdateCard
    include Service::Base
    include BoardWriteLock

    options do
      attribute :raw_card_params, default: -> { {} }
      attribute :constraint_fix
      attribute :skip_workflows, :boolean, default: false
      attribute :publish_evictions, :boolean, default: true
    end

    params do
      attribute :board_id, :integer
      attribute :id, :integer
      attribute :topic_id, :integer
      attribute :column_id, :integer
      attribute :title, :string
      attribute :notes
      attribute :after_card_id, :integer
      attribute :assigned_to_name, :string
      attribute :attachment_upload_ids, :array
      attribute :removed_attachment_upload_ids, :array
      attribute :tag_ids, :array
      attribute :tag_names, :array

      validates :board_id, presence: true
      validates :id, presence: true

      validate do
        if topic_id.present? && attachment_changes?
          errors.add(:base, I18n.t("boards.errors.attachments_require_floater"))
        end
      end

      def attachment_changes?
        attachment_upload_ids.present? || removed_attachment_upload_ids.present?
      end
    end

    model :board
    policy :can_write

    transaction(requires_new: true) do
      step :lock_board
      policy :can_write
      model :card
      policy :can_see_card_topic
      policy :notes_within_length_limit
      model :column
      policy :accepts_attachment_changes
      step :capture_original_state
      step :resolve_promotion
      step :update_attributes
      step :place_and_save
      only_if(:placed_topic_card) { step :ensure_topic_placement }
      step :log_history
    end

    private

    def fetch_board(params:)
      Board.find_by(id: params.board_id)
    end

    def can_write(board:, guardian:)
      guardian.can_write_board?(board)
    end

    def fetch_card(board:, params:)
      board.cards.find_by(id: params.id)
    end

    def can_see_card_topic(card:, guardian:)
      !card.topic? || card.topic.blank? || guardian.can_discover_topic?(card.topic)
    end

    # Notes are always sent with an edit, so only new notes are held to the limit,
    # letting cards with older, longer notes still have other fields edited.
    def notes_within_length_limit(card:, params:)
      params.notes.nil? || params.notes == card.notes ||
        params.notes.to_s.length <= Card::MAX_NOTES_LENGTH
    end

    def capture_original_state(card:)
      context[:original_column_id] = card.column_id
      context[:adopted_floater_id] = nil
      context[:notes_changed] = false
    end

    def accepts_attachment_changes(card:, params:)
      card.floater? || !params.attachment_changes?
    end

    def fetch_column(board:, card:, params:)
      if params.column_id.present?
        board.columns.find_by(id: params.column_id)
      else
        card.column
      end
    end

    def resolve_promotion(card:, column:, params:, guardian:, options:, board:)
      return unless card.floater? && params.topic_id.present?

      topic = Topic.find_by(id: params.topic_id)
      raise Discourse::NotFound if topic.nil?
      raise Discourse::InvalidAccess.new unless guardian.can_discover_topic?(topic)
      if Category.exists?(topic_id: topic.id)
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.category_definition_topic"))
      end

      card_assignee = card.assigned_to
      validate_assignment_carry_over!(card_assignee, column, guardian)

      apply_column_changes!(topic, column, guardian, options)

      existing = board.cards.find_by(topic:, column:)
      if existing
        adopt_existing_topic_card!(card, existing, guardian)
      else
        card.assign_attributes(
          topic_id: topic.id,
          title: nil,
          inline_onebox_data: nil,
          notes: nil,
          tag_ids: [],
          assigned_to: nil,
          updated_by_id: guardian.user.id,
        )
      end

      assign_card_assignee_to_topic(card_assignee, topic, column, guardian)
      context[:promoted] = true
    end

    def apply_column_changes!(topic, column, guardian, options)
      constraint_fix = options.constraint_fix.presence || context[:constraint_fix]
      changes = ColumnTopicChanges.new(topic:, column:, guardian:, constraint_fix:)
      TopicMutator.apply!(
        topic:,
        column:,
        guardian:,
        changes:,
        skip_workflows: options.skip_workflows,
      )
    end

    def update_attributes(card:, params:, guardian:, options:)
      raw = options.raw_card_params.presence || context[:raw_card_params] || {}
      if card.floater? && !context[:promoted]
        card.title = params.title || card.title
        card.inline_onebox_data = nil if param_provided?(raw, "title")
        card.notes = raw.key?("notes") ? raw["notes"] : card.notes
        # Placement may save the card before the final save, hiding this from saved_change_to_notes?.
        context[:notes_changed] = card.notes_changed?
        card.notes_editor_id = guardian.user.id if context[:notes_changed]
        if raw.key?("tag_ids") || raw.key?("tag_names")
          card.tag_ids = resolve_all_tag_ids(params.tag_ids, params.tag_names, guardian)
        end
        card.assigned_to = resolve_assignee(raw["assigned_to_name"], guardian) if raw.key?(
          "assigned_to_name",
        )
        card.updated_by_id = guardian.user.id
        context[:card_edited] = true
      elsif !context[:promoted]
        card.updated_by_id = guardian.user.id
      end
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

    def param_provided?(raw, key)
      raw.key?(key) || raw.key?(key.to_sym)
    end

    def place_and_save(card:, column:, params:, guardian:, options:, board:, original_column_id:)
      raw = options.raw_card_params.presence || context[:raw_card_params] || {}
      tags_changed = raw.key?("tag_ids") || raw.key?("tag_names")
      position_first = raw.key?("after_card_id") && raw["after_card_id"].blank?
      column_changed = !context[:promoted] && column.id != card.column_id
      column_changed_for_topic_card = column_changed && card.topic? && card.topic.present?

      if column_changed_for_topic_card &&
           board.cards.exists?(topic_id: card.topic_id, column_id: column.id)
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.topic_already_in_column"))
      end

      if context[:promoted] || column_changed || raw.key?("after_card_id")
        CardOrdering.place_card!(
          card,
          column:,
          after_card_id: params.after_card_id,
          position_first:,
        )
      end

      if card.floater? && (column.id != original_column_id || tags_changed)
        LooseCardTagMutator.apply_to_card!(card:, column:)
      end
      apply_column_changes!(card.topic, column, guardian, options) if column_changed_for_topic_card

      card.save!
      if context[:promoted]
        card.clear_attachments!
      else
        card.update_attachments!(
          user: guardian.user,
          add: params.attachment_upload_ids,
          remove: params.removed_attachment_upload_ids,
        )
      end
      if column_changed
        context[:column_changed_details] = {
          from: board.columns.find_by(id: original_column_id)&.title,
          to: column.title,
        }
      end
    end

    def placed_topic_card(card:, original_column_id:)
      card.topic? && (context[:promoted] || card.column_id != original_column_id)
    end

    def ensure_topic_placement(card:, column:, guardian:, options:)
      TopicSync.ensure_placement!(
        card:,
        column:,
        guardian:,
        publish_evictions: options.publish_evictions,
      )
    end

    # TODO (martin) These are very light on details for now,
    # this whole service needs a big refactor to avoid doing
    # so much and to make it easier to track details for
    # history logging. For now let's at least get the events
    # tracking and add the details later.
    def log_history(card:, params:, guardian:)
      if context[:card_edited]
        Boards::CardHistory.create!(
          card:,
          board: card.board,
          acting_user: guardian.user,
          action: Boards::CardHistory.actions[:card_edited],
        )
      end

      if context[:column_changed_details]
        Boards::CardHistory.create!(
          card:,
          board: card.board,
          acting_user: guardian.user,
          action: Boards::CardHistory.actions[:card_moved],
          details: context[:column_changed_details],
        )
      end
    end

    def adopt_existing_topic_card!(floater, existing, guardian)
      existing.updated_by_id = guardian.user.id
      floater.destroy!
      context[:original_column_id] = existing.column_id
      context[:adopted_floater_id] = floater.id
      context[:card] = existing
    end

    def validate_assignment_carry_over!(assignee, column, guardian)
      return if assignee.blank?
      return unless defined?(::Assigner)
      return if column.move_to_assigned.present? && column.move_to_assigned != "*"

      unless guardian.can_assign?
        raise Discourse::InvalidAccess.new(I18n.t("boards.errors.cannot_assign"))
      end
    end

    def assign_card_assignee_to_topic(assignee, topic, column, guardian)
      return if assignee.blank?
      return unless defined?(::Assigner)
      return if column.move_to_assigned.present? && column.move_to_assigned != "*"

      result = ::Assigner.new(topic, guardian.user).assign(assignee, skip_small_action_post: true)

      unless result[:success]
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.assignment_carry_over_failed"))
      end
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
