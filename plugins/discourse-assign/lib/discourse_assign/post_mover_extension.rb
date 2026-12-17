# frozen_string_literal: true

module DiscourseAssign
  module PostMoverExtension
    private

    def move_posts_to(topic)
      DiscourseAssign::TrackingPosts.defer_reconcile { super }
    end
  end
end
