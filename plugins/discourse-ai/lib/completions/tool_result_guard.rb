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
      SHORT_RESULT_TOKENS = 100
      # Huge results are tokenized in slices so counting stops once over the limit.
      SCAN_CHARS = 64_000
      OMISSION_NOTICE =
        "\n[… %{count} characters omitted to fit the context window. Narrow the request (filters, ranges, pagination) to see more.]\n"

      def initialize(llm, **capacity_options)
        @llm = llm
        @capacity_options = capacity_options
      end

      # @param results [Array<String>] contents of one batch of tool results
      # @param kept [Array<Integer>] indices of results a tool already fitted at item
      #   boundaries (see next_result_limit); these stay whole and the others share
      #   what is left of the batch
      # @return [Array<String>] the same contents in order, shortened where needed
      def cap(results, kept: [])
        return results if results.empty? || result_limit <= 0

        sizes = results.map { |text| capped_size(text) }
        kept = kept.select { |index| sizes[index] && sizes[index] <= result_limit }.to_set
        shared =
          sizes.each_index.reject { |index| kept.include?(index) }.map { |index| sizes[index] }
        remaining = [batch_budget - kept.sum { |index| sizes[index] }, 0].max
        limit = [batch_limit(shared, remaining), notice_tokens].max
        results.each_with_index.map do |text, index|
          !kept.include?(index) && sizes[index] > limit ? truncate(text, limit) : text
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

      def result_limit
        @result_limit ||= [MAX_RESULT_TOKENS, (input_budget * RESULT_SHARE).floor].min
      end

      # Tokens the next result of a batch can use before it is shortened, given the
      # tokens earlier results use (see batch_size). Tools that can cut their own
      # results cleanly, at item boundaries, fit them to this. Infinite when the guard
      # shortens nothing. The batch keeps room for one short result after it, such as
      # a tool's error.
      def next_result_limit(used)
        return Float::INFINITY if result_limit <= 0

        [result_limit, batch_budget - used - SHORT_RESULT_TOKENS].min
      end

      # Tokens one result counts for in its batch.
      def batch_size(text)
        return 0 if result_limit <= 0

        [capped_size(text), result_limit].min
      end

      private

      def batch_budget
        (input_budget * BATCH_SHARE).floor
      end

      # Largest per-result limit whose capped total fits the remaining budget.
      def batch_limit(sizes, remaining)
        sizes = sizes.map { |size| [size, result_limit].min }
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
