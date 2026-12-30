# frozen_string_literal: true

module DiscourseAi
  module AiBot
    # The post also contains collapsible tool details. Only the answer and
    # completed tool output count as a reply or go to the HTTP stream.
    class PostReplyBuffer
      attr_reader :visible

      def initialize(raw, show_thinking:, streaming:, &on_partial)
        @raw = raw
        @prefix_length = raw.length
        @show_thinking = show_thinking
        @on_partial = on_partial
        @deferred = [] if on_partial && !streaming
        @visible = +""
        @custom_replies = []
      end

      def append(partial, placeholder = nil, type = nil)
        return false if type == :structured_output && !partial.finished?

        if %i[thinking partial_tool partial_invoke].include?(type)
          if !@show_thinking
            @separate_text = true if @visible.present?
            return false
          end
          open_thinking if partial.present? || placeholder.present?
          @raw << "\n\n" if partial.present? && !@raw.end_with?("\n")
          @raw << partial
        else
          close_thinking if partial.present?
          @custom_replies << partial if type == :custom_raw && partial.present?
          if partial.present? && (@separate_text || type == :custom_raw)
            append_visible("\n\n") if @raw.present? && !@raw.end_with?("\n\n")
            @separate_text = false
          end
          append_visible(partial)
        end
        true
      end

      def finish(incomplete_reason)
        @separate_text = false
        if @visible.blank? || (incomplete_reason && incomplete_reason != :truncated)
          # The provider can fail after an approval has already been queued.
          @visible.replace(@custom_replies.join("\n\n"))
          @raw[@prefix_length..] = @visible
          @deferred&.replace(@visible.empty? ? [] : [@visible.dup])
          @thinking = false
        else
          close_thinking
        end
      end

      def flush
        @deferred&.each(&@on_partial)
      end

      def close_thinking
        return unless @thinking
        @raw << "\n" unless @raw.end_with?("\n")
        @raw << "</details>\n\n"
        @thinking = false
      end

      private

      def append_visible(partial)
        @raw << partial
        @visible << partial
        if @deferred
          @deferred << partial
        else
          @on_partial&.call(partial)
        end
      end

      def open_thinking
        return if @thinking
        @raw << "\n\n" if @raw.present? && !@raw.end_with?("\n")
        @raw << "<details class='ai-thinking'><summary>#{I18n.t("discourse_ai.ai_bot.thinking")}</summary>\n\n"
        @thinking = true
      end
    end
  end
end
