# frozen_string_literal: true

class PostRepliesQuery
  DIRECT_REPLIES_LIMIT = 20
  MODES = %w[reply_ids direct_replies reply_history].freeze

  Result = Data.define(:post, :posts, :replies)

  class InvalidSelector < StandardError
  end

  def self.call(post_id:, guardian:, mode: "reply_ids", after_post_number: nil)
    post_id = Discourse::Utils.exact_integer(post_id)
    cursor = Discourse::Utils.exact_integer(after_post_number) unless after_post_number.nil?
    if !post_id&.positive? || MODES.exclude?(mode) ||
         (!after_post_number.nil? && (!cursor || cursor.negative?))
      raise InvalidSelector
    end

    post = PostReadQuery.by_id(post_id:, guardian:)
    return unless post

    yield post if block_given?

    if mode == "reply_ids"
      return Result.new(post:, posts: nil, replies: visible_reply_ids(post, guardian))
    end

    posts =
      if mode == "direct_replies"
        direct_replies(post, guardian, cursor)
      else
        reply_history(post, guardian)
      end
    Result.new(post:, posts:, replies: nil)
  end

  def self.visible_reply_ids(post, guardian)
    replies = post.reply_ids(guardian)
    visible_ids =
      Post
        .with_deleted
        .where(topic_id: post.topic_id, id: replies.pluck(:id))
        .find_each(batch_size: 100)
        .with_object(Set.new) do |reply_post, ids|
          reply_post.association(:topic).target = post.topic
          ids << reply_post.id if guardian.can_see?(reply_post)
        end
    replies.select { |reply| visible_ids.include?(reply[:id]) }
  end
  private_class_method :visible_reply_ids

  def self.direct_replies(post, guardian, after_post_number)
    after_post_number = [after_post_number.to_i, 1].max
    post_ids =
      post
        .replies
        .secured(guardian)
        .where(post_number: after_post_number + 1..)
        .order(:post_number)
        .limit(DIRECT_REPLIES_LIMIT)
        .pluck(:id)
    return [] if post_ids.empty?

    posts =
      TopicView
        .new(post.topic, guardian.user, post_ids:, include_related: false, include_suggested: false)
        .posts
        .index_by(&:id)
    post_ids.filter_map do |id|
      reply = posts[id]
      reply if guardian.can_see?(reply)
    end
  end
  private_class_method :direct_replies

  def self.reply_history(post, guardian)
    TopicView
      .new(
        post.topic,
        guardian.user,
        include_suggested: false,
        include_related: false,
        reply_history_for: post.id,
      )
      .posts
      .select { |reply| guardian.can_see?(reply) }
  end
  private_class_method :reply_history
end
