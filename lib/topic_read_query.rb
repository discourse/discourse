# frozen_string_literal: true

class TopicReadQuery
  DEFAULT_PAGE_SIZE = 5
  MAX_PAGE_SIZE = 50
  MAX_SELECTION_SIZE = 100

  Result = Data.define(:topic, :posts, :has_more)

  def self.call(topic_id:, guardian:, limit:, start_post_number: 1, post_numbers: nil)
    if !limit.is_a?(Integer) || !limit.between?(1, MAX_SELECTION_SIZE) ||
         !start_post_number.is_a?(Integer) || !start_post_number.positive?
      raise Discourse::InvalidParameters
    end

    topic = Topic.find_by(id: topic_id)
    return unless topic && guardian.can_see?(topic)

    yield topic if block_given?

    posts = Post.secured(guardian).where(topic_id: topic.id)
    posts = posts.where(post_number: post_numbers) if post_numbers.present?
    posts =
      posts
        .where(post_number: start_post_number..)
        .order(:post_number)
        .limit(limit + 1)
        .includes(:topic, :user)
        .to_a

    Result.new(topic:, posts: posts.first(limit), has_more: posts.length > limit)
  end
end
