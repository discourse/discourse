# frozen_string_literal: true

module Boards
  class TopicMutator
    def self.apply!(topic:, column:, guardian:, category_id: nil, tag_ids_to_add: [])
      constraint_fix = category_id.present? || tag_ids_to_add.present?
      return unless constraint_fix || mutates_topic?(column)

      user = guardian.user
      raise Discourse::InvalidAccess.new unless user
      raise Discourse::InvalidAccess.new unless guardian.can_edit?(topic)

      if constraint_fix
        apply_constraint_fix!(topic:, column:, guardian:, category_id:, tag_ids_to_add:)
      else
        move_topic_to_category(topic, column, guardian, user)
        move_topic_tags(topic, column, guardian)
      end
      move_topic_assignment(topic, column, guardian, user)
      move_topic_status(topic, column, guardian, user)
    end

    def self.apply_constraint_fix!(topic:, column:, guardian:, category_id:, tag_ids_to_add:)
      category_id = column.move_to_category_id || category_id
      if category_id.blank? || topic.category_id == category_id
        move_topic_tags(topic, column, guardian, tag_ids_to_add:)
        return
      end

      guardian.ensure_can_move_topic_to_category!(Category.find(category_id))
      tag_ids =
        ColumnTagResolver.resolve_tag_ids(current_tag_ids: topic.tag_ids | tag_ids_to_add, column:)
      changes = { category_id: }
      if tag_ids.sort != topic.tag_ids.sort
        guardian.ensure_can_edit_tags!(topic)
        ensure_tag_limit!(tag_ids)
        changes[:tags] = Card.ordered_tags(tag_ids).map(&:name)
      end

      first_post = topic.first_post || topic.posts.with_deleted.order(:post_number).first
      raise Discourse::NotFound unless first_post

      revised =
        first_post.revise(
          guardian.user,
          changes,
          guardian:,
          bypass_bump: true,
          validate_post: false,
          bypass_rate_limiter: true,
          skip_revision: true,
        )
      if !revised || topic.reload.category_id != category_id || (tag_ids - topic.tag_ids).present?
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.topic_does_not_match_constraints"),
              )
      end
    end

    def self.mutates_topic?(column)
      return true if column.move_to_category_id.present?
      return true if column.move_to_status.present?
      return true if column.move_to_assigned.present?
      column.board.columns.any? { |c| c.tag_id.present? }
    end

    def self.move_topic_to_category(topic, column, guardian, user)
      return if column.move_to_category_id.blank?

      category = Category.find_by(id: column.move_to_category_id)
      raise Discourse::NotFound.new if category.blank?

      guardian.ensure_can_move_topic_to_category!(category)

      options = {
        bypass_bump: true,
        validate_post: false,
        bypass_rate_limiter: true,
        skip_revision: true,
      }

      topic.first_post.revise(user, { category_id: category.id }, options)
    end

    def self.move_topic_tags(topic, column, guardian, tag_ids_to_add: [])
      resolved_tag_ids =
        ColumnTagResolver.resolve_tag_ids(current_tag_ids: topic.tag_ids | tag_ids_to_add, column:)
      return if resolved_tag_ids.sort == topic.tag_ids.sort

      guardian.ensure_can_edit_tags!(topic) if tag_ids_to_add.present?
      ensure_tag_limit!(resolved_tag_ids)
      updated_tags = Card.ordered_tags(resolved_tag_ids).map(&:name)
      DiscourseTagging.tag_topic_by_names(topic, guardian, updated_tags)
    end

    def self.ensure_tag_limit!(tag_ids)
      limit = SiteSetting.max_tags_per_topic
      if tag_ids.size > limit
        raise Discourse::InvalidParameters.new(I18n.t("tags.too_many_tags_for_topic", count: limit))
      end
    end
    private_class_method :ensure_tag_limit!

    def self.move_topic_assignment(topic, column, guardian, user)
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
        assigner.assign(target) if target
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
