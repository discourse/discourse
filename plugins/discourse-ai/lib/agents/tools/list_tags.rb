#frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListTags < Tool
        def self.signature
          {
            name: name,
            description: "Will list the 100 most popular tags on the current discourse instance",
          }
        end

        def self.name
          "tags"
        end

        def self.legacy_names
          ["discourse_list_tags"]
        end

        def self.translation_key
          "tags"
        end

        def invoke
          tags =
            DiscourseTagging
              .visible_tags(Guardian.new)
              .where("public_topic_count > 0")
              .order(public_topic_count: :desc)
              .limit(100)
              .pluck(:name, :public_topic_count)

          @last_count = tags.length

          format_results(tags, ["Name", "Topic Count"])
        end

        private

        def description_args
          { count: @last_count || 0 }
        end
      end
    end
  end
end
