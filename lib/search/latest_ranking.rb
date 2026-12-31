# frozen_string_literal: true

class Search
  class LatestRanking
    CANDIDATE_POSTS = 10_000

    def order(posts, aggregate:)
      if aggregate
        posts.order("MAX(posts.created_at) DESC")
      else
        posts.reorder("posts.created_at DESC")
      end
    end

    def outranks_others_sql
      "MAX(posts.created_at) >= '#{since}'"
    end

    def candidate_topics_sql(needed:)
      return if !since

      "SELECT topic_id FROM posts WHERE deleted_at IS NULL AND created_at >= '#{since}'"
    end

    private

    def since
      @since ||=
        Post
          .order(created_at: :desc)
          .offset(CANDIDATE_POSTS)
          .limit(1)
          .pluck(Arel.sql("posts.created_at::text"))
          .first
    end
  end
end
