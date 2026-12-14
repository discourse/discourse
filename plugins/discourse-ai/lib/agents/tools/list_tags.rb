#frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListTags < Tool
        include ForumRead

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def self.signature
          {
            name: name,
            description: "Will list the 100 most popular tags on the current discourse instance",
          }
        end

        def self.name
          "tags"
        end

        def invoke
          column_names = { name: "Name", public_topic_count: "Topic Count" }

          guardian = forum_guardian
          tags =
            if guardian.authenticated?
              private_tags(guardian)
            else
              DiscourseTagging
                .filter_visible(Tag.where("public_topic_count > 0"), guardian)
                .order(public_topic_count: :desc)
                .limit(100)
                .pluck(:id, *column_names.keys)
            end

          read_snapshot&.record_forum_reads(tag_ids: tags.map(&:first))
          @last_count = tags.length

          format_results(tags.map { |_, name, count| [name, count] }, column_names.values)
        end

        private

        def private_tags(guardian)
          categories = guardian.allowed_category_ids
          counts = CategoryTagStat.where(category_id: categories).where("topic_count > 0")
          total = "SUM(category_tag_stats.topic_count)"
          unrestricted_admin =
            guardian.is_admin? && !SiteSetting.suppress_secured_categories_from_admin
          unless unrestricted_admin || guardian.can_see_shared_draft?
            # category counters include unpublished shared drafts
            drafts =
              TopicTag
                .joins(:topic)
                .where(topic_id: SharedDraft.select(:topic_id), topics: { category_id: categories })
                .group(:tag_id)
                .select("tag_id, COUNT(*) AS draft_count")
            counts =
              counts.joins(
                "LEFT JOIN (#{drafts.to_sql}) drafts ON drafts.tag_id = category_tag_stats.tag_id",
              )
            total += " - COALESCE(MAX(drafts.draft_count), 0)"
          end
          counts =
            counts.group("category_tag_stats.tag_id").select(
              "category_tag_stats.tag_id, #{total} AS total",
            )

          Tag
            .visible(guardian)
            .joins("JOIN (#{counts.to_sql}) counts ON counts.tag_id = tags.id")
            .where("counts.total > 0")
            .order(Arel.sql("counts.total DESC, tags.id"))
            .limit(100)
            .pluck(:id, :name, Arel.sql("counts.total"))
        end

        def description_args
          { count: @last_count || 0 }
        end
      end
    end
  end
end
