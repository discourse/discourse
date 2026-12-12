# frozen_string_literal: true

class LatestPostsQuery
  PAGE_SIZE = 50

  Page =
    Data.define(:posts, :scanned_count, :next_before_post_id, :page_size) do
      def full?
        scanned_count == page_size
      end
    end

  def initialize(user:, guardian:)
    @user = user
    @guardian = guardian
  end

  def public_posts(before_post_id: nil)
    posts =
      Post
        .public_posts
        .visible
        .where(post_type: Post.types[:regular])
        .where(categories: { id: Category.secured(guardian).select(:id) })
        .order(id: :desc)
        .includes(topic: %i[category localizations])
        .includes(user: %i[primary_group flair_group])
        .includes(:reply_to_user)
        .limit(PAGE_SIZE)
    posts =
      posts.where.not(topic_id: SharedDraft.select(:topic_id)) unless guardian.can_see_shared_draft?
    before_post_id ? posts.where("posts.id < ?", before_post_id) : posts
  end

  def public_page(before_post_id: nil, replies_only: false, page_size: PAGE_SIZE)
    cursor = Discourse::Utils.exact_integer(before_post_id) unless before_post_id.nil?
    page_size = Discourse::Utils.exact_integer(page_size)
    if !page_size&.between?(1, PAGE_SIZE) || (!before_post_id.nil? && !cursor&.positive?) ||
         !(replies_only == true || replies_only == false)
      raise Discourse::InvalidParameters
    end

    posts = public_posts(before_post_id: cursor).limit(page_size)
    posts = posts.includes(:localizations) if SiteSetting.content_localization_enabled
    posts = posts.to_a
    rows = replies_only ? posts.select { |post| post.post_number > 1 } : posts
    Page.new(
      posts: rows,
      scanned_count: posts.length,
      next_before_post_id: posts.last&.id,
      page_size:,
    )
  end

  def private_posts(before_post_id: nil)
    allowed_user_topics = TopicAllowedUser.where(user_id: user.id).select(:topic_id)
    allowed_group_ids = GroupUser.where(user_id: user.id).select(:group_id)
    allowed_group_topics = TopicAllowedGroup.where(group_id: allowed_group_ids).select(:topic_id)
    allowed_topics =
      Topic.where(id: allowed_user_topics).or(Topic.where(id: allowed_group_topics)).select(:id)

    posts =
      Post
        .private_posts
        .where(post_type: Topic.visible_post_types(user))
        .order(id: :desc)
        .includes(topic: :category)
        .includes(user: %i[primary_group flair_group])
        .includes(:reply_to_user)
        .limit(PAGE_SIZE)
    posts = guardian.filter_hidden_posts(posts)
    posts = posts.where(topic_id: allowed_topics) if !user.admin?
    before_post_id ? posts.where("posts.id < ?", before_post_id) : posts
  end

  private

  attr_reader :user, :guardian
end
