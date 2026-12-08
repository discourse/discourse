# frozen_string_literal: true

module DiscourseAi
  module Agents
    class ToolDiscovery
      MINIMUM_SELECTED_TOOLS = 15
      MAX_QUERIES = 6
      MAX_QUERY_LENGTH = 120
      MAX_CANDIDATES = 4
      MAX_DESCRIPTION_LENGTH = 180
      MAX_LOADED_TOOLS = 16
      TERM_PATTERN = /[[:alnum:]][[:alnum:]\p{M}]*/u

      def self.deferable?(tool, custom_tools: {})
        return custom_tools[tool.tool_id]&.deferable? == true if tool <= Tools::Custom

        # registered tools can retain their original base class after a reload
        tool != Tools::SearchUploadedDocuments && tool != Tools::ViewImage &&
          !(tool <= Tools::SpawnAgent) && !(tool <= Tools::Mcp) &&
          tool.method(:custom_system_message).super_method.nil? &&
          tool.method(:inject_prompt).super_method.nil?
      end

      def self.for(available_tools, forced_tools:)
        custom_tool_ids =
          (available_tools - forced_tools).filter_map do |tool|
            tool.tool_id if tool <= Tools::Custom
          end
        custom_tools = AiTool.where(id: custom_tool_ids).select(:id, :script).index_by(&:id)
        deferred, eager =
          available_tools.partition do |tool|
            !forced_tools.include?(tool) && deferable?(tool, custom_tools:)
          end
        return if deferred.empty?

        catalog =
          available_tools.to_h do |tool|
            name, description = tool.signature.values_at(:name, :description)
            [
              name.to_s.downcase,
              { tool:, name:, description: description.to_s.truncate(MAX_DESCRIPTION_LENGTH) },
            ]
          end
        return if catalog.key?(Tools::ToolDiscovery.name)

        new(eager, catalog)
      end

      def initialize(eager, catalog)
        @eager = eager + [Tools::ToolDiscovery]
        @catalog = catalog
        @loaded = []
      end

      def active_tools
        @eager + @loaded
      end

      def load_requested_tools(names)
        requested_tools = names.filter_map { |name| @catalog[name.to_s.downcase]&.fetch(:tool) }
        available_slots = [MAX_QUERIES, MAX_LOADED_TOOLS - @loaded.length].min
        new_tools = (requested_tools.uniq - active_tools).first(available_slots)
        @loaded.concat(new_tools)
        new_tools.present?
      end

      def lookup(queries)
        if !queries.is_a?(Array) || !queries.length.between?(1, MAX_QUERIES) ||
             queries.any? { |query|
               !query.is_a?(String) || query.blank? || query.length > MAX_QUERY_LENGTH
             }
          return { error: "Provide 1 to #{MAX_QUERIES} short tool names or search queries." }
        end

        { results: queries.uniq.map { |query| lookup_query(query.strip.downcase) } }
      end

      private

      def active?(tool)
        @eager.include?(tool) || @loaded.include?(tool)
      end

      def lookup_query(query)
        if (exact_match = @catalog[query] || @catalog[query.tr(" ", "_")])
          tool = exact_match[:tool]
          return { query:, available: exact_match[:name] } if active?(tool)

          if load_requested_tools([exact_match[:name]])
            return { query:, loaded: exact_match[:name] }
          end
          return { query:, error: "The tool loading limit for this reply was reached." }
        end

        substring_terms, word_terms =
          query
            .scan(TERM_PATTERN)
            .uniq
            .partition { |term| term.match?(/[\p{Han}\p{Hiragana}\p{Katakana}\p{Thai}]/u) }
        matches =
          @catalog.filter_map do |name, entry|
            score =
              matching_term_count(name, word_terms, substring_terms) * 3 +
                matching_term_count(entry[:description].downcase, word_terms, substring_terms)
            [score, entry] if score.positive?
          end
        candidates =
          matches
            .sort_by { |score, entry| [-score, active?(entry[:tool]) ? 1 : 0, entry[:name]] }
            .first(MAX_CANDIDATES)
            .map do |_, entry|
              candidate = entry.slice(:name, :description)
              candidate[:available] = true if active?(entry[:tool])
              candidate
            end
        { query:, candidates: }
      end

      def matching_term_count(text, word_terms, substring_terms)
        (word_terms & text.scan(TERM_PATTERN)).length +
          substring_terms.count { |term| text.include?(term) }
      end
    end
  end
end
