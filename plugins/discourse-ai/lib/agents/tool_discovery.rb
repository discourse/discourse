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

      def self.deferable?(tool)
        # registered tools can retain their original base class after a reload
        tool != Tools::SearchUploadedDocuments && tool != Tools::ViewImage &&
          !(tool <= Tools::SpawnAgent) && !(tool <= Tools::Mcp) &&
          tool.method(:custom_system_message).super_method.nil? &&
          tool.method(:inject_prompt).super_method.nil?
      end

      def self.for(available_tools, forced_tools:)
        if available_tools.any? { |tool|
             tool.signature[:name].to_s.casecmp?(Tools::ToolDiscovery.name)
           }
          return
        end

        deferred, eager =
          available_tools.partition { |tool| deferable?(tool) && !forced_tools.include?(tool) }
        new(eager, deferred) if deferred.present?
      end

      def initialize(eager, deferred)
        @eager = eager + [Tools::ToolDiscovery]
        @catalog = deferred.index_by { |tool| tool.signature[:name].to_s.downcase }
        @loaded = []
      end

      def active_tools
        @eager + @loaded
      end

      def unloaded_tool?(name)
        tool = @catalog[name.to_s.downcase]
        tool.present? && !@loaded.include?(tool) && @loaded.length < MAX_LOADED_TOOLS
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

      def lookup_query(query)
        if (tool = @catalog[query] || @catalog[query.tr(" ", "_")])
          if @loaded.include?(tool) || @loaded.length < MAX_LOADED_TOOLS
            @loaded |= [tool]
            return { query:, loaded: tool.signature[:name] }
          end
          return { query:, error: "The tool loading limit for this reply was reached." }
        end

        terms = query.scan(/[[:alnum:]]+/).uniq
        matches =
          @catalog.filter_map do |name, candidate|
            signature = candidate.signature
            description = signature[:description].to_s.truncate(MAX_DESCRIPTION_LENGTH)
            name_terms = name.scan(/[[:alnum:]]+/)
            description_terms = description.downcase.scan(/[[:alnum:]]+/)
            score = (terms & name_terms).length * 3 + (terms & description_terms).length
            [score, signature[:name], description] if score.positive?
          end
        candidates =
          matches
            .sort_by { |score, name, _| [-score, name] }
            .first(MAX_CANDIDATES)
            .map { |_, name, description| { name:, description: } }
        { query:, candidates: }
      end
    end
  end
end
