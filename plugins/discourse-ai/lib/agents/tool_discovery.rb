# frozen_string_literal: true

module DiscourseAi
  module Agents
    class ToolDiscovery
      MINIMUM_SELECTED_TOOLS = 15
      MAX_QUERIES = 6
      MAX_QUERY_LENGTH = 120
      MAX_CANDIDATES = 4
      MAX_DESCRIPTION_LENGTH = 180
      MAX_PROMPT_CATALOG_BYTES = 3072
      MAX_LOADED_TOOLS = 16
      BM25_K1 = 1.2
      BM25_B = 0.75
      TERM_PATTERN = /[[:alnum:]][[:alnum:]\p{M}]*/u

      def self.deferable?(tool, custom_tools: {})
        return custom_tools[tool.tool_id]&.deferable? == true if tool <= Tools::Custom

        # registered tools can retain their original base class after a reload
        tool != Tools::SearchUploadedDocuments && tool != Tools::ViewImage &&
          !(tool <= Tools::SpawnAgent) && tool.method(:custom_system_message).super_method.nil? &&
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

      def canonical_name?(name)
        @catalog.key?(name.to_s.downcase)
      end

      def prompt_catalog
        names =
          @catalog.filter_map do |name, entry|
            name if !active?(entry[:tool]) && name.match?(/\A[a-z0-9_-]+\z/)
          end
        bytes = 0
        names
          .sort
          .take_while { |name| (bytes += name.bytesize + 2) <= MAX_PROMPT_CATALOG_BYTES }
          .join(", ")
      end

      def load_requested_tools(names)
        requested_tools =
          names.filter_map { |name| catalog_entry(name.to_s.downcase)&.fetch(:tool) }
        available_slots = [MAX_QUERIES, MAX_LOADED_TOOLS - @loaded.length].min
        new_tools = (requested_tools.uniq - active_tools).first(available_slots)
        follow_ups = connector_follow_ups(new_tools).uniq - active_tools - new_tools
        @loaded.concat(new_tools, follow_ups.first(available_slots - new_tools.size))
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

      def catalog_entry(name)
        @catalog[name] ||
          @catalog.values.find do |entry|
            entry[:tool].legacy_names.any? { |legacy_name| legacy_name.casecmp?(name) }
          end
      end

      def connector_follow_ups(tools)
        tools
          .select { |tool| tool <= Tools::Mcp }
          .flat_map do |tool|
            description = tool.signature[:description]
            next [] unless description.is_a?(String)

            names = description.scan(/`([^`\s]+)`/).flatten
            next [] if names.empty?

            @catalog.values.filter_map do |entry|
              candidate = entry[:tool]
              if candidate <= Tools::Mcp && candidate.server_id == tool.server_id &&
                   names.include?(candidate.tool_name)
                candidate
              end
            end
          end
      end

      def active?(tool)
        @eager.include?(tool) || @loaded.include?(tool)
      end

      def lookup_query(query)
        if (exact_match = catalog_entry(query) || catalog_entry(query.tr(" ", "_")))
          tool = exact_match[:tool]
          return { query:, available: exact_match[:name] } if active?(tool)

          if load_requested_tools([exact_match[:name]])
            return { query:, loaded: exact_match[:name] }
          end
          return { query:, error: "The tool loading limit for this reply was reached." }
        end

        candidates =
          search_scores(query)
            .sort_by { |entry, score| [-score, active?(entry[:tool]) ? 1 : 0, entry[:name]] }
            .first(MAX_CANDIDATES)
            .map do |entry, _|
              candidate = entry.slice(:name, :description)
              candidate[:available] = true if active?(entry[:tool])
              candidate
            end
        { query:, candidates: }
      end

      def search_scores(query)
        documents = search_documents
        scores = Hash.new(0.0)

        query
          .scan(TERM_PATTERN)
          .uniq
          .each do |term|
            match_substring = term.match?(/[\p{Han}\p{Hiragana}\p{Katakana}\p{Thai}]/u)
            matches =
              documents.filter_map do |entry, text, frequencies, length_normalization|
                frequency = frequencies[term]
                frequency ||= 1 if match_substring && text.include?(term)
                [entry, frequency, length_normalization] if frequency
              end
            next if matches.empty?

            term_weight = Math.log(1 + (documents.size - matches.size + 0.5) / (matches.size + 0.5))
            matches.each do |entry, frequency, length_normalization|
              scores[entry] += term_weight * frequency * (BM25_K1 + 1) /
                (frequency + length_normalization)
            end
          end

        scores
      end

      def search_documents
        @search_documents ||=
          begin
            documents =
              @catalog.values.map do |entry|
                text = "#{entry[:name]} #{entry[:description]}".downcase
                terms = text.scan(TERM_PATTERN)
                [entry, text, terms.tally, terms.length]
              end
            average_length = [documents.sum(&:last), 1].max.fdiv(documents.size)
            documents.map! do |entry, text, frequencies, length|
              length_normalization = BM25_K1 * (1 - BM25_B + BM25_B * length / average_length)
              [entry, text, frequencies, length_normalization]
            end
          end
      end
    end
  end
end
