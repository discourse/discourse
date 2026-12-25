# frozen_string_literal: true

module DiscourseSuggestedEdits
  class RegisterFilters
    def self.register(plugin)
      plugin.add_filter_custom_filter("with") do |scope, filter_values, guardian|
        if SiteSetting.suggested_edits_enabled && filter_values.include?("suggested-edits")
          scope.where(id: reviewable_topic_ids(guardian))
        else
          scope
        end
      end

      # Search runs this block on the search instance, which holds the guardian.
      plugin.register_search_advanced_filter(/\Awith:suggested-edits\z/i) do |posts|
        posts.where(
          topic_id: DiscourseSuggestedEdits::RegisterFilters.reviewable_topic_ids(@guardian),
        )
      end

      plugin.register_modifier(:topics_filter_options) do |results, guardian|
        if guardian.can_review_suggested_edits_in_topic_list?
          results << {
            name: "with:suggested-edits",
            description: I18n.t("discourse_suggested_edits.filter.description"),
            type: "text",
          }
        end
        results
      end
    end

    def self.reviewable_topic_ids(guardian)
      SuggestedEdit.pending.reviewable_by(guardian).joins(:post).select("posts.topic_id")
    end
  end
end
