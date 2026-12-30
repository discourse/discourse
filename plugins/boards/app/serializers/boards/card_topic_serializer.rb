# frozen_string_literal: true

module Boards
  class CardTopicSerializer < ApplicationSerializer
    attributes :id,
               :title,
               :unicode_title,
               :slug,
               :category_id,
               :tags,
               :bumped_at,
               :last_posted_at,
               :closed,
               :image_url,
               :posts_count,
               :highest_post_number,
               :last_read_post_number

    attribute :last_poster
    attribute :assigned_to_user
    attribute :assigned_to_group
    attribute :all_assigned_users
    attribute :assignments
    attribute :topic_assignments
    attribute :indirectly_assigned_to
    attribute :assignment_note
    attribute :assignment_status

    def unicode_title
      Emoji.gsub_emoji_to_unicode(object.title)
    end

    def tags
      tags_by_id = @options[:tags_by_id]
      return object.tags.filter_map { |tag| tags_by_id[tag.id]&.name } unless tags_by_id.nil?

      return [] unless SiteSetting.tagging_enabled

      DiscourseTagging.filter_visible(object.tags, scope).pluck(:name)
    end

    def highest_post_number
      (scope.is_whisperer? && object.highest_staff_post_number) || object.highest_post_number
    end

    def last_read_post_number
      topic_user&.last_read_post_number
    end

    def include_last_read_post_number?
      topic_user.present?
    end

    def last_poster
      poster = object.last_poster
      { username: poster.username, avatar_template: poster.avatar_template }
    end

    def include_last_poster?
      object.last_poster.present?
    end

    def assigned_to_user
      assigned = object.assignment.assigned_to
      { username: assigned.username, avatar_template: assigned.avatar_template }
    end

    def include_assigned_to_user?
      assignment_metadata_visible? && object.respond_to?(:assignment) &&
        object.assignment&.assigned_to.is_a?(User)
    end

    def assigned_to_group
      group = object.assignment.assigned_to
      AssignedGroupSerializer.new(group, scope:, root: false).as_json
    end

    def include_assigned_to_group?
      assignment_metadata_visible? && object.respond_to?(:assignment) &&
        object.assignment&.assigned_to.is_a?(Group)
    end

    def all_assigned_users
      @all_assigned_users ||=
        visible_assignments
          .filter_map { |a| serialize_user(a.assigned_to) }
          .uniq { |u| u[:username] }
    end

    def include_all_assigned_users?
      all_assigned_users.present?
    end

    def assignments
      visible_assignments.filter_map { |a| serialize_assignment(a) }
    end

    def include_assignments?
      assignments.present?
    end

    def topic_assignments
      direct_assignments =
        visible_assignments.select { |assignment| assignment.target_type == "Topic" }
      ActiveModel::ArraySerializer.new(
        direct_assignments,
        each_serializer: DiscourseAssign::AssignmentSerializer,
        scope:,
      ).as_json
    end

    def include_topic_assignments?
      assignment_metadata_visible?
    end

    def indirectly_assigned_to
      visible_assignments
        .select { |assignment| assignment.target_type == "Post" }
        .to_h do |assignment|
          assignee = assignment.assigned_to
          serializer = assignee.is_a?(User) ? BasicUserSerializer : AssignedGroupSerializer
          [
            assignment.target_id,
            {
              assigned_to: serializer.new(assignee, scope:, root: false).as_json,
              post_number: assignment.target.post_number,
              assignment_note: assignment.note,
              assignment_status: assignment.status,
            },
          ]
        end
    end

    def include_indirectly_assigned_to?
      assignment_metadata_visible?
    end

    def assignment_note
      object.assignment&.note
    end

    def assignment_status
      object.assignment&.status
    end

    def include_assignment_note?
      assignment_metadata_visible?
    end

    def include_assignment_status?
      assignment_metadata_visible? && SiteSetting.enable_assign_status
    end

    private

    def topic_user
      @topic_user ||= @options.fetch(:topic_users_by_topic, {})[object.id]
    end

    def visible_assignments
      return [] if !assignment_metadata_visible?

      assignments =
        @options.fetch(:assignments_by_topic, {}).fetch(object.id, nil) || fallback_assignments
      assignments.select { |assignment| assignment_target_visible?(assignment) }
    end

    def fallback_assignments
      return [] unless defined?(Assignment)
      Assignment.active.where(topic_id: object.id).includes(:assigned_to, :target)
    end

    def assignment_metadata_visible?
      return false unless defined?(Assignment)

      SiteSetting.assigns_public || (scope.respond_to?(:can_assign?) && scope.can_assign?(object))
    end

    def assignment_target_visible?(assignment)
      return true if assignment.target_type != "Post"

      assignment.target.present? && scope.present? && scope.can_see?(assignment.target)
    end

    def serialize_user(user)
      return unless user.is_a?(User)
      { username: user.username, avatar_template: user.avatar_template }
    end

    def serialize_assignment(assignment)
      assignee = assignment.assigned_to
      result = {
        id: assignment.id,
        target_type: assignment.target_type,
        target_id: assignment.target_id,
      }

      if assignee.is_a?(User)
        result[:username] = assignee.username
        result[:avatar_template] = assignee.avatar_template
      elsif assignee.is_a?(Group)
        result[:group_name] = assignee.name
      end

      result[:post_number] = assignment.target&.post_number if assignment.target_type == "Post"

      result
    end
  end
end
