# frozen_string_literal: true

module Boards
  class TopicMutator
    def self.apply!(
      topic:,
      column:,
      guardian:,
      changes: ColumnTopicChanges.new(topic:, column:, guardian:)
    )
      original_category_id = topic.category_id
      changes.apply!
      category_changed = original_category_id != topic.category_id
      assignment = ColumnAssignment.new(topic:, guardian:, category_changed:)
      assignment.apply!(column.move_to_assigned)

      return if column.move_to_status.blank?

      closing = column.move_to_status == "closed"
      return if topic.closed? == closing

      guardian.ensure_can_edit!(topic) unless category_changed
      allowed = closing ? guardian.can_close_topic?(topic) : guardian.can_open_topic?(topic)
      raise Discourse::InvalidAccess unless allowed

      assignment.validate_reopening! unless closing
      topic.update_status("closed", closing, guardian.user)
    end
  end
end
