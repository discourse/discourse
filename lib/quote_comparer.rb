# frozen_string_literal: true

class QuoteComparer
  def self.whitespace
    " \t\r\n"
  end

  def initialize(topic_id, post_number, text, quoting_post: nil)
    @topic_id = topic_id
    @post_number = post_number
    @text = text
    @quoting_post = quoting_post
    @parent_post = visible_parent_post
  end

  # This algorithm is far from perfect, but it follows the Discourse
  # philosophy of "catch the obvious cases, leave moderation for the
  # complicated ones"
  def missing?
    @parent_post.blank?
  end

  def modified?
    return false if @parent_post.blank?
    return true if @text.blank?

    parent_text =
      Nokogiri::HTML5.fragment(@parent_post.cooked).text.delete(QuoteComparer.whitespace)
    text = @text.delete(QuoteComparer.whitespace)

    !parent_text.include?(text)
  end

  private

  # Posts the quoting post's audience cannot see (private messages, restricted
  # categories, deleted posts) are treated as missing. Otherwise the
  # quote-modified and quote-post-not-found markers baked into the cooked
  # HTML would let a user probe the existence and contents of posts they
  # do not have access to.
  def visible_parent_post
    return if @quoting_post.blank? || @topic_id.blank? || @post_number.blank?

    parent_post =
      Post.includes(topic: %i[category shared_draft]).find_by(
        topic_id: @topic_id,
        post_number: @post_number,
      )
    return if parent_post.blank? || parent_post.hidden? || parent_post.topic.blank?
    return if !post_type_visible?(parent_post)
    return if !topic_visible_to_quoting_audience?(parent_post.topic)

    parent_post
  end

  def post_type_visible?(parent_post)
    Topic.visible_post_types.include?(parent_post.post_type) ||
      (@quoting_post.whisper? && parent_post.whisper?)
  end

  def topic_visible_to_quoting_audience?(parent_topic)
    return true if Guardian.new.can_see_topic?(parent_topic)

    quoting_topic = @quoting_post.topic
    return false if quoting_topic.blank?
    return true if quoting_topic.id == parent_topic.id

    !quoting_topic.private_message? && !parent_topic.private_message? &&
      parent_topic.shared_draft.nil? && quoting_topic.category_id.present? &&
      quoting_topic.category_id == parent_topic.category_id &&
      !email_in_stranger_category?(parent_topic.category)
  end

  def email_in_stranger_category?(category)
    category&.read_restricted? && category.email_in.present? && category.email_in_allow_strangers
  end
end
