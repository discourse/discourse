# frozen_string_literal: true

module Boards
  class TopicMutator
    def self.apply!(
      topic:,
      column:,
      guardian:,
      category_id: nil,
      tag_ids_to_add: [],
      enforce_assignment: false
    )
      category_id ||= column.move_to_category_id
      return unless mutates_topic?(topic, column, category_id:, tag_ids_to_add:)

      user = guardian.user
      raise Discourse::InvalidAccess.new unless user
      raise Discourse::InvalidAccess.new unless guardian.can_edit?(topic)

      apply_category_and_tags!(topic:, column:, guardian:, category_id:, tag_ids_to_add:)
      move_topic_assignment(topic, column, guardian, user, enforce_assignment:)
      move_topic_status(topic, column, guardian, user)
    end

    def self.apply_category_and_tags!(topic:, column:, guardian:, category_id:, tag_ids_to_add:)
      category_id ||= column.move_to_category_id
      if category_id.blank? || topic.category_id == category_id
        move_topic_tags(topic, column, guardian, tag_ids_to_add:)
        return
      end

      category = Category.find_by(id: category_id)
      raise Discourse::NotFound unless category
      guardian.ensure_can_move_topic_to_category!(category)
      tag_ids =
        ColumnTagResolver.resolve_tag_ids(current_tag_ids: topic.tag_ids | tag_ids_to_add, column:)
      parent_tag_ids = DiscourseTagging.missing_tag_parents(tag_ids, category:).values.flatten
      expected_tag_ids = tag_ids | parent_tag_ids
      changes = { category_id: }
      if expected_tag_ids.sort != topic.tag_ids.sort
        guardian.ensure_can_edit_tags!(topic)
        ensure_tag_limit!(tag_ids)
        changes[:tags] = Card.ordered_tags(tag_ids).map(&:name)
      end

      first_post = topic.first_post || topic.posts.with_deleted.order(:post_number).first
      raise Discourse::NotFound unless first_post

      Topic.transaction do
        revised =
          first_post.revise(
            guardian.user,
            changes,
            guardian:,
            bypass_bump: true,
            validate_post: false,
            bypass_rate_limiter: true,
            skip_revision: true,
            skip_tag_change_notifications: true,
            validate_tags_with_parents: true,
          )
        if !revised || topic.reload.category_id != category_id ||
             (expected_tag_ids - topic.tag_ids).present?
          raise Discourse::InvalidParameters.new(
                  I18n.t("boards.errors.topic_does_not_match_constraints"),
                )
        end
      end
    end

    def self.mutates_topic?(topic, column, category_id:, tag_ids_to_add:)
      return true if category_id.present? && category_id != topic.category_id
      return true if column.move_to_status.present?
      return true if column.move_to_assigned.present? && column.move_to_assigned != "*"

      current_tag_ids = topic.tag_ids
      return false if current_tag_ids.empty? && tag_ids_to_add.empty? && column.tag_id.blank?

      resolved_tag_ids =
        ColumnTagResolver.resolve_tag_ids(
          current_tag_ids: current_tag_ids | tag_ids_to_add,
          column:,
        )
      !ColumnTagResolver.topic_matches_column_tags?(topic:, column:, resolved_tag_ids:)
    end
    private_class_method :mutates_topic?

    def self.move_topic_tags(topic, column, guardian, tag_ids_to_add: [])
      resolved_tag_ids =
        ColumnTagResolver.resolve_tag_ids(current_tag_ids: topic.tag_ids | tag_ids_to_add, column:)
      return if ColumnTagResolver.topic_matches_column_tags?(topic:, column:, resolved_tag_ids:)

      guardian.ensure_can_edit_tags!(topic) if tag_ids_to_add.present?
      ensure_tag_limit!(resolved_tag_ids)
      updated_tags = Card.ordered_tags(resolved_tag_ids).map(&:name)
      board_tag_ids = column.board.tag_ids
      tagged =
        DiscourseTagging.tag_topic_by_names(topic, guardian, updated_tags) do |tags|
          saved_tag_ids = tags.map(&:id)
          if (resolved_tag_ids - saved_tag_ids).present? ||
               (board_tag_ids.present? && !board_tag_ids.intersect?(saved_tag_ids))
            raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
          end
        end
      unless tagged
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
      end
    end

    def self.ensure_tag_limit!(tag_ids)
      limit = SiteSetting.max_tags_per_topic
      if tag_ids.size > limit
        raise Discourse::InvalidParameters.new(I18n.t("tags.too_many_tags_for_topic", count: limit))
      end
    end
    private_class_method :ensure_tag_limit!

    def self.move_topic_assignment(topic, column, guardian, user, enforce_assignment:)
      return if column.move_to_assigned.blank?
      return unless defined?(::Assigner)

      return if column.move_to_assigned == "*"

      validate_assignment_permission!(topic, guardian)

      assigner = ::Assigner.new(topic, user)

      case column.move_to_assigned
      when "nobody"
        assigner.unassign
        topic
          .posts
          .joins(:assignment)
          .where(assignments: { active: true })
          .find_each { |post| ::Assigner.new(post, user).unassign }
      else
        target = User.find_by(username_lower: column.move_to_assigned.downcase)
        target ||= Group.find_by(name: column.move_to_assigned)
        return unless target || enforce_assignment

        result = assigner.assign(target)
        already_assigned = %i[already_assigned group_already_assigned].include?(result[:reason])
        if enforce_assignment && !result[:success] && !already_assigned
          raise Discourse::InvalidParameters.new(
                  I18n.t("boards.errors.column_assignment_not_applied"),
                )
        end
      end
    end

    def self.move_topic_status(topic, column, guardian, user)
      return if column.move_to_status.blank?

      enabled = column.move_to_status == "closed"
      validate_status_permission!(topic, guardian, enabled)
      topic.update_status("closed", enabled, user)
    end

    def self.validate_assignment_permission!(topic, guardian)
      raise Discourse::InvalidAccess.new unless guardian.respond_to?(:can_assign?)
      raise Discourse::InvalidAccess.new unless guardian.can_assign?(topic)
    end

    def self.validate_status_permission!(topic, guardian, closing)
      allowed = closing ? guardian.can_close_topic?(topic) : guardian.can_open_topic?(topic)
      raise Discourse::InvalidAccess.new unless allowed
    end
  end
end
