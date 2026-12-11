# frozen_string_literal: true

class PostRepliesQuery
  DIRECT_REPLIES_LIMIT = 20
  DESCENDANT_PAGE_SIZE = 50
  DESCENDANT_WALK_LIMIT = 500
  MODES = %w[reply_ids direct_replies reply_history].freeze

  Result = Data.define(:post, :posts, :replies, :next_after_post_number)

  class InvalidSelector < StandardError
  end

  def self.call(
    post_id:,
    guardian:,
    mode: "reply_ids",
    after_post_number: nil,
    page_descendants: false
  )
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
      if page_descendants
        replies, next_after_post_number = descendant_page(post, guardian, cursor || 0)
        return Result.new(post:, posts: nil, replies:, next_after_post_number:)
      end
      return(
        Result.new(
          post:,
          posts: nil,
          replies: visible_reply_ids(post, guardian),
          next_after_post_number: nil,
        )
      )
    end

    posts =
      if mode == "direct_replies"
        direct_replies(post, guardian, cursor)
      else
        reply_history(post, guardian)
      end
    Result.new(post:, posts:, replies: nil, next_after_post_number: nil)
  end

  def self.descendant_page(post, guardian, cursor)
    raise InvalidSelector if cursor > 2_147_483_647

    reachable = reachable_descendant_page(post, guardian, cursor)
    return reachable if reachable

    candidates =
      Post
        .secured(guardian)
        .where(topic_id: post.topic_id)
        .where("post_number > ?", cursor)
        .order(:post_number)
        .limit(DESCENDANT_PAGE_SIZE + 1)
        .pluck(:id, :post_number)
    return [], nil if candidates.empty?

    has_more = candidates.length > DESCENDANT_PAGE_SIZE
    page = candidates.first(DESCENDANT_PAGE_SIZE)
    # Walk backward from a bounded window. The path can cross hidden or quoted parents.
    descendants =
      DB.query(
        <<~SQL,
          WITH RECURSIVE paths(reply_id, ancestor_id, level) AS (
            SELECT posts.id, posts.id, 0
            FROM posts
            WHERE posts.id IN (:page_ids)
              AND posts.id <> :post_id
              AND 1 = (
                SELECT count(*)
                FROM post_replies AS relation
                WHERE relation.reply_post_id = posts.id AND relation.post_id <> posts.id
              )
            UNION
            SELECT paths.reply_id, parent.id, paths.level + 1
            FROM paths
            JOIN post_replies AS relation ON relation.reply_post_id = paths.ancestor_id
            JOIN posts AS parent ON parent.id = relation.post_id
            WHERE paths.ancestor_id <> :post_id
              AND parent.id <> paths.ancestor_id
              AND paths.level < :max_level
              AND parent.topic_id = :topic_id
          )
          SELECT reply_id AS id, min(level) AS level
          FROM paths
          WHERE ancestor_id = :post_id
          GROUP BY reply_id
        SQL
        page_ids: page.map(&:first),
        post_id: post.id,
        topic_id: post.topic_id,
        max_level: Post::MAX_REPLY_LEVEL,
      )
    by_id = descendants.index_by(&:id)
    visible = visible_reply_ids_for(post, guardian, by_id.keys)
    replies = page.filter_map { |id, _| { id:, level: by_id[id].level } if visible.include?(id) }
    [replies, (page.last.last if has_more)]
  end
  private_class_method :descendant_page

  def self.reachable_descendant_page(post, guardian, cursor)
    visible_posts = Post.secured(guardian).where(topic_id: post.topic_id).select(:id)
    rows =
      DB.query(
        <<~SQL,
          WITH RECURSIVE walk(id, level) AS (
            SELECT :root_id, 0
            UNION
            SELECT reply.id, walk.level + 1
            FROM walk
            JOIN post_replies AS relation ON relation.post_id = walk.id
            JOIN posts AS reply ON reply.id = relation.reply_post_id
            WHERE reply.id <> walk.id
              AND reply.topic_id = :topic_id
              AND walk.level < :max_level
          ), visited AS MATERIALIZED (
            SELECT id, level FROM walk LIMIT :visit_limit
          ), scan AS (
            SELECT count(*) AS visits FROM visited
          )
          SELECT scan.visits, page.*
          FROM scan
          LEFT JOIN LATERAL (
            SELECT post.id, post.post_number, min(visited.level) AS level
            FROM visited
            JOIN posts AS post ON post.id = visited.id
            WHERE scan.visits < :visit_limit
              AND visited.level > 0
              AND post.id <> :root_id
              AND post.post_number > :cursor
              AND post.id IN (#{visible_posts.to_sql})
              AND 1 = (
                SELECT count(*) FROM post_replies
                WHERE reply_post_id = post.id AND post_id <> reply_post_id
              )
            GROUP BY post.id, post.post_number
            ORDER BY post.post_number
            LIMIT :page_limit
          ) AS page ON true
          ORDER BY page.post_number
        SQL
        root_id: post.id,
        topic_id: post.topic_id,
        max_level: Post::MAX_REPLY_LEVEL,
        visit_limit: DESCENDANT_WALK_LIMIT + 1,
        cursor:,
        page_limit: DESCENDANT_PAGE_SIZE + 1,
      )
    # Crowded reply trees use a bounded candidate window so subsequent pages remain reachable.
    return if rows.first.visits > DESCENDANT_WALK_LIMIT

    rows.reject! { |row| row.id.nil? }
    has_more = rows.length > DESCENDANT_PAGE_SIZE
    page = rows.first(DESCENDANT_PAGE_SIZE)
    visible = visible_reply_ids_for(post, guardian, page.map(&:id))
    replies = page.filter_map { |row| { id: row.id, level: row.level } if visible.include?(row.id) }
    [replies, (page.last.post_number if has_more)]
  end
  private_class_method :reachable_descendant_page

  def self.visible_reply_ids(post, guardian)
    replies = post.reply_ids(guardian)
    visible_ids = visible_reply_ids_for(post, guardian, replies.pluck(:id))
    replies.select { |reply| visible_ids.include?(reply[:id]) }
  end
  private_class_method :visible_reply_ids

  def self.visible_reply_ids_for(post, guardian, ids)
    Post
      .with_deleted
      .where(topic_id: post.topic_id, id: ids)
      .find_each(batch_size: 100)
      .with_object(Set.new) do |reply_post, visible_ids|
        reply_post.association(:topic).target = post.topic
        visible_ids << reply_post.id if guardian.can_see?(reply_post)
      end
  end
  private_class_method :visible_reply_ids_for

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
