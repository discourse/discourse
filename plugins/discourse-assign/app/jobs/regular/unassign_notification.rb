# frozen_string_literal: true

module Jobs
  class UnassignNotification < ::Jobs::Base
    def execute(args)
      %i[topic_id assigned_to_id assigned_to_type assignment_id].each do |argument|
        raise Discourse::InvalidParameters.new(argument) if args[argument].nil?
      end

      assignment = Assignment.new(args.slice(:topic_id, :assigned_to_id, :assigned_to_type))
      target = assignment_target(args)
      assignment.assigned_users.each do |user|
        Assigner.publish_topic_tracking_state(assignment.topic, user.id, target:)
      end
      Notification
        .for_assignment(args[:assignment_id])
        .where(user: assignment.assigned_users, topic: assignment.topic)
        .destroy_all
    end

    private

    # Jobs enqueued before the target was carried along have no target, so only
    # the topic visibility can be checked for them.
    def assignment_target(args)
      return if args[:target_type] != Post.name

      Post.with_deleted.find_by(id: args[:target_id])
    end
  end
end
