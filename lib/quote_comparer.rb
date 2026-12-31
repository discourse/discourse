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

    parent_post = Post.find_by(topic_id: @topic_id, post_number: @post_number)
    return if parent_post.blank? || parent_post.hidden?
    return parent_post if Guardian.new.can_see_post?(parent_post)

    return if parent_post.topic.blank? || @quoting_post.topic.blank? || @quoting_post.topic.trashed?
    return if parent_post.topic_id != @quoting_post.topic_id

    whisper_to_whisper = @quoting_post.whisper? && parent_post.whisper?
    return if Guardian.new.can_see_topic?(parent_post.topic) && !whisper_to_whisper

    same_topic_visible =
      Topic.visible_post_types.include?(parent_post.post_type) || whisper_to_whisper
    return if !same_topic_visible

    user_ids = [
      @quoting_post.user_id,
      @quoting_post.last_editor_id,
      @quoting_post.try(:rendering_user_id),
      *@quoting_post.post_revisions.pluck(:user_id),
    ].compact.uniq
    return if user_ids.empty?

    users_by_id = User.where(id: user_ids).index_by(&:id)
    parent_post if user_ids.all? { |id| Guardian.new(users_by_id[id]).can_see_post?(parent_post) }
  end
end
