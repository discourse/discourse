# frozen_string_literal: true

class Search
  class RelevanceRanking
    DEFAULT_PRIORITY = 2

    def initialize(search:, text_query:, title_query:)
      @search = search
      @text_query = text_query
      @title_query = title_query
    end

    def order(posts, aggregate:)
      [category_priority, title_rank, text_rank].compact.each do |ranking|
        posts = posts.order(aggregate ? "MAX(#{ranking}) DESC" : "#{ranking} DESC")
      end
      posts
    end

    def outranks_others_sql
      <<~SQL
        MAX(#{category_priority}) > #{DEFAULT_PRIORITY} OR (
          MAX(#{category_priority}) = #{DEFAULT_PRIORITY} AND MAX(#{title_rank}) > 0
        )
      SQL
    end

    def candidate_topics_sql(needed:)
      return if !@title_query || !enough_title_matches?(needed)

      <<~SQL
        #{title_matches_sql}
        UNION ALL
        SELECT prioritized_topics.id
        FROM topics prioritized_topics
        WHERE prioritized_topics.deleted_at IS NULL
          AND prioritized_topics.archetype <> '#{Archetype.private_message}'
          AND prioritized_topics.category_id IN (
            SELECT id FROM categories WHERE search_priority = #{Searchable::PRIORITIES[:very_high]}
          )
      SQL
    end

    private

    def enough_title_matches?(needed)
      ActiveRecord::Base.connection.select_values("#{title_matches_sql} LIMIT #{needed}").size >=
        needed
    end

    def title_matches_sql
      <<~SQL
        SELECT topic_search_data.topic_id
        FROM topic_search_data
        WHERE topic_search_data.search_data @@ #{@title_query}
      SQL
    end

    def title_rank
      "(#{ts_rank_cd(@title_query)} * #{weights})" if @title_query
    end

    def text_rank
      @text_query ? "(#{ts_rank_cd(@text_query)} * #{weights})" : weights
    end

    def ts_rank_cd(query)
      <<~SQL
        TS_RANK_CD(
          #{SiteSetting.search_ranking_weights.present? ? "'#{SiteSetting.search_ranking_weights}'," : ""}
          post_search_data.search_data,
          #{query},
          #{SiteSetting.search_ranking_normalization}|32
        )
      SQL
    end

    def category_priority
      <<~SQL
        (
          CASE categories.search_priority
          WHEN #{Searchable::PRIORITIES[:very_high]}
          THEN 3
          WHEN #{Searchable::PRIORITIES[:very_low]}
          THEN 1
          ELSE #{DEFAULT_PRIORITY}
          END
        )
      SQL
    end

    def weights
      @weights ||=
        begin
          rank_sort_priorities =
            DiscoursePluginRegistry.apply_modifier(
              :search_rank_sort_priorities,
              [["topics.archived", 0.85], ["topics.closed", 0.9]],
              @search,
            )

          <<~SQL
          (
            CASE categories.search_priority
              WHEN #{Searchable::PRIORITIES[:low]}
              THEN #{SiteSetting.category_search_priority_low_weight.to_f}
              WHEN #{Searchable::PRIORITIES[:high]}
              THEN #{SiteSetting.category_search_priority_high_weight.to_f}
              ELSE 1.0
            END
            *
            CASE
              #{rank_sort_priorities.sort_by { |_, pri| -pri }.map { |k, v| "WHEN #{k} THEN #{v}" }.join("\n")}
              ELSE 1.0
            END
          )
        SQL
        end
    end
  end
end
