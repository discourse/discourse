# frozen_string_literal: true

module DiscourseAi
  module Completions
    # The single size guard for tool results entering a prompt, whatever produced
    # them (built-in, custom, MCP, subagent or client tools). Each result gets at most
    # the smaller of MAX_RESULT_TOKENS and RESULT_SHARE of the input budget; one batch
    # gets at most BATCH_SHARE, shared so small results stay whole and only the largest
    # shrink. Results are shortened, never dropped, so every call keeps its result;
    # a result never shrinks below its omission notice.
    class ToolResultGuard
      MAX_RESULT_TOKENS = 25_000
      RESULT_SHARE = 0.25
      BATCH_SHARE = 0.5
      # Huge results are tokenized in slices so counting stops once over the limit.
      SCAN_CHARS = 64_000
      OMISSION_NOTICE =
        "\n[… %{count} characters omitted to fit the context window. Narrow the request (filters, ranges, pagination) to see more.]\n"

      def initialize(llm, **capacity_options)
        @llm = llm
        @capacity_options = capacity_options
      end

      # @param results [Array<String>] contents of one batch of tool results
      # @param refit [Proc, nil] called with a result's index and a fits check for its
      #   limit; returns a shorter content that the producer cut cleanly, or nil
      # @return [Array<String>] the same contents in order, shortened where needed
      def cap(results, refit: nil)
        return results if results.empty? || result_limit <= 0

        sizes = results.map { |text| capped_size(text) }
        limit = [batch_limit(sizes), notice_tokens].max
        results.each_with_index.map do |text, index|
          next text if sizes[index] <= limit

          fits = ->(candidate) { capped_size(candidate) <= limit }
          refitted = refit&.call(index, fits)
          refitted && fits.call(refitted) ? refitted : truncate(text, limit)
        end
      end

      # Tokens the text can occupy once capped (result limit + 1 when over it).
      def capped_size(text)
        total = 0
        (0...text.length).step(SCAN_CHARS) do |offset|
          total += tokenizer.encode(text[offset, SCAN_CHARS]).length
          return result_limit + 1 if total > result_limit
        end
        total
      end

      private

      def result_limit
        @result_limit ||= [MAX_RESULT_TOKENS, (input_budget * RESULT_SHARE).floor].min
      end

      # Largest per-result limit whose capped total fits the batch budget.
      def batch_limit(sizes)
        sizes = sizes.map { |size| [size, result_limit].min }
        remaining = (input_budget * BATCH_SHARE).floor
        return result_limit if sizes.sum <= remaining

        sorted = sizes.sort
        sorted.each_with_index do |size, index|
          share = remaining / (sorted.length - index)
          return share if size > share
          remaining -= size
        end
        result_limit
      end

      def input_budget
        @input_budget ||=
          begin
            probe = Prompt.new(messages: [{ type: :user, content: "." }])
            _, capacity = @llm.prompt_capacity(probe, **@capacity_options)
            capacity.positive? ? capacity : @llm.max_prompt_tokens.to_i
          end
      end

      # Keeps the head and tail, where tool output usually carries its structure and
      # conclusion, and says how much of the middle was dropped.
      def truncate(text, limit)
        kept = limit - notice_tokens
        head_ids = edge_ids(text, kept * 2 / 3, from_end: false)
        tail_ids = edge_ids(text, kept - head_ids.length, from_end: true)
        head = decode(head_ids)
        tail = decode(tail_ids)
        omitted = text.length - head.length - tail.length
        return text if omitted <= 0
        "#{head}#{format(OMISSION_NOTICE, count: omitted)}#{tail}"
      end

      # Token ids of the first or last `count` tokens, encoding only as much as needed.
      def edge_ids(text, count, from_end:)
        ids = []
        offset = 0
        while ids.length < count && offset < text.length
          length = [SCAN_CHARS, text.length - offset].min
          slice = from_end ? text[text.length - offset - length, length] : text[offset, length]
          encoded = tokenizer.encode(slice)
          ids = from_end ? encoded + ids : ids + encoded
          offset += length
        end
        from_end ? ids.last(count) : ids.first(count)
      end

      def decode(token_ids)
        return "" if token_ids.empty?
        tokenizer.decode(token_ids).to_s.scrub("")
      end

      def notice_tokens
        @notice_tokens ||= tokenizer.size(format(OMISSION_NOTICE, count: 1_000_000))
      end

      def tokenizer
        @llm.tokenizer
      end
    end
  end
end
