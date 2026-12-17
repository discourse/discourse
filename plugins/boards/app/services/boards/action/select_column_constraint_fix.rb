# frozen_string_literal: true

module Boards
  class Action::SelectColumnConstraintFix < Service::ActionBase
    option :topic
    option :column
    option :guardian

    def call
      board = column.board
      return {} unless board.has_constraints?

      # Validation adds errors to the topic. Keep rejected candidates out of the actual edit.
      preview = Topic.find(topic.id)
      fixes = category_fixes(board)
      fixes.each do |fix|
        next if fixes.many? && !assignment_allowed?(fix.fetch(:category_id))
        return fix if fits?(preview, fix)

        repair_tags(board).each do |tag|
          candidate = fix.merge(tag_names: [tag.name])
          return candidate if fits?(preview, candidate)
        end
      end

      raise Discourse::InvalidParameters.new(
              I18n.t("boards.errors.topic_does_not_match_constraints"),
            )
    end

    private

    def category_fixes(board)
      category_id = column.move_to_category_id || topic.category_id
      return [{}] if board.category_ids.blank? || board.category_ids.include?(category_id)

      categories = Category.where(id: board.category_ids).index_by(&:id)
      current, others = board.category_ids.partition { |id| id == topic.category_id }
      (current + others).filter_map do |id|
        category = categories[id]
        next unless category && guardian.can_see_category?(category)
        if id != topic.category_id
          next if category.uncategorized? && !SiteSetting.allow_uncategorized_topics
          next unless guardian.can_move_topic_to_category?(category)
        end
        { category_id: id }
      end
    end

    def repair_tags(board)
      @repair_tags ||=
        Tag.visible(guardian).where(id: board.tag_ids, target_tag_id: nil).order(:name).to_a
    end

    def fits?(preview, fix)
      preview.errors.clear
      changes = ColumnTopicChanges.new(topic: preview, column:, guardian:, constraint_fix: fix)
      board = column.board
      return false if changes.missing_tags? || !board.matches_constraints?(changes)
      if !column.tag_id && topic.visible? &&
           board.columns.any? { |sibling| changes.tag_ids.include?(sibling.tag_id) }
        return false
      end

      if changes.tag_selection
        return false if changes.tag_names.size > SiteSetting.max_tags_per_topic
        changes.tag_selection.valid?
      elsif changes.new_category
        DiscourseTagging.validate_category_tags(
          guardian,
          preview,
          changes.new_category,
          preview.tags.map(&:name),
        )
      else
        true
      end
    end

    def assignment_allowed?(category_id)
      name = column.move_to_assigned
      return true if name.blank? || %w[* nobody].include?(name)
      return true unless defined?(::Assigner) && SiteSetting.assign_enabled

      assignee = User.find_by_username(name) || Group.find_by(name:)
      return false unless assignee

      candidate = Topic.find(topic.id)
      candidate.category_id = category_id
      assigner = ::Assigner.new(candidate, guardian.user)
      return true if category_id == topic.category_id && assigner.assigned_to?(assignee)

      guardian.can_assign?(candidate) && !assigner.assignee_eligibility_failure(assignee)
    end
  end
end
