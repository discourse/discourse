# frozen_string_literal: true

class PostReadQuery
  def self.by_id(post_id:, guardian:, include_deleted: true)
    posts = include_deleted ? Post.with_deleted : Post.all
    post = posts.includes(:user).find_by(id: post_id)
    return unless post

    topics = include_deleted ? Topic.with_deleted : Topic.all
    topic = topics.find_by(id: post.topic_id)
    return unless topic && guardian.can_see?(topic)

    post.association(:topic).target = topic
    post if guardian.can_see?(post)
  end

  def self.by_number(topic_id:, post_number:, guardian:)
    post = Post.includes(:topic, :user).find_by(topic_id:, post_number:)
    post if post&.topic && guardian.can_see?(post.topic) && guardian.can_see_post?(post)
  end
end
