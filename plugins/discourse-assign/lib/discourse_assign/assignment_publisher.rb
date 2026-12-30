# frozen_string_literal: true

module DiscourseAssign
  # Publishes assignment updates and topic refreshes over MessageBus. We wait
  # for the transaction to commit because clients could otherwise see changes
  # that roll back. We then reload the records to work out who gets the update.
  #
  # Call `AssignmentPublisher.assigned(assignment)` after creating or reactivating
  # an assignment, or editing its note or status. Pass the original assignment
  # to `AssignmentPublisher.unassigned(assignment)` after removing or deactivating it.
  #
  # When closing a topic deactivates several assignments, call
  # `AssignmentPublisher.refresh_topic(topic.id, refresh_stream: true)` once
  # to reload the topic and its post stream.
  class AssignmentPublisher
    class << self
      def assigned(assignment)
        assignment_id = assignment.id
        post_id = assignment.target_id if assignment.target_type == "Post"

        after_commit("the assignment", assignment_id:, topic_id: assignment.topic_id, post_id:) do
          committed_assignment = Assignment.active.find_by(id: assignment_id)
          target = committed_assignment&.target
          next if !target
          next publish_changed(target) if multiple_topic_assignees?(target)

          publish(
            target,
            assigned_type: committed_assignment.assigned_to_type,
            assignment: committed_assignment,
          )
        end
      end

      def unassigned(assignment)
        topic_id = assignment.topic_id
        post_id = assignment.target_id if assignment.target_type == "Post"
        assigned_type = assignment.assigned_to_type

        after_commit("the unassignment", assignment_id: assignment.id, topic_id:, post_id:) do
          target = post_id ? Post.find_by(id: post_id, topic_id:) : Topic.find_by(id: topic_id)
          next if !target

          if Assignment.active.exists?(target:)
            publish_changed(target) if target.is_a?(Topic)
            next
          end

          publish(target, assigned_type:)
        end
      end

      def refresh_topic(topic_id, assignment_id: nil, refresh_stream: false)
        after_commit("the topic refresh", topic_id:, assignment_id:) do
          topic = Topic.find_by(id: topic_id)
          next if !topic

          if refresh_stream
            audience = topic.secure_audience_publish_messages
            next if audience[:group_ids] == [] || audience[:user_ids] == []

            MessageBus.publish(
              "/topic/#{topic_id}",
              { reload_topic: true, refresh_stream: true },
              audience,
            )
          else
            topic.first_post&.publish_change_to_clients!(:revised, reload_topic: true)
          end
        end
      end

      private

      def multiple_topic_assignees?(target)
        target.is_a?(Topic) && SiteSetting.assign_allow_multiple_topic_assignees
      end

      def publish_changed(topic)
        user_ids = AssignmentPermissions.assignment_audience(topic, topic:)
        return if user_ids.empty?

        MessageBus.publish(
          "/staff/topic-assignment",
          { type: "changed", topic_id: topic.id },
          user_ids:,
        )
      end

      def publish(target, assigned_type:, assignment: nil)
        post_target = target.is_a?(Post)
        topic = post_target ? target.topic : target
        return if !topic

        user_ids = AssignmentPermissions.assignment_audience(target, topic:)
        return if user_ids.empty?

        payload = {
          type: assignment ? "assigned" : "unassigned",
          topic_id: topic.id,
          post_id: post_target && target.id,
          post_number: post_target && target.post_number,
          assigned_type:,
          assignment_note: assignment&.note,
          assignment_status: assignment&.status,
        }

        if assignment
          assignee = assignment.assigned_to
          return if !assignee

          serializer = assignee.is_a?(User) ? BasicUserSerializer : BasicGroupSerializer
          payload[:assigned_to] = serializer.new(assignee, scope: Guardian.new, root: false).as_json
        end

        MessageBus.publish("/staff/topic-assignment", payload, user_ids:)
      end

      def after_commit(change, **record_ids)
        DB.after_commit do
          yield
        rescue StandardError => error
          ids = record_ids.compact.map { |key, value| "#{key}=#{value}" }.join(", ")
          Discourse.warn_exception(error, message: "Assign: failed to publish #{change} (#{ids})")
        end
      end
    end
  end
end
