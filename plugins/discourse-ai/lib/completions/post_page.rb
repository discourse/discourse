# frozen_string_literal: true

module DiscourseAi
  module Completions
    class PostPage < Hash
      def initialize(result, rows_key: :posts, cursor: nil)
        super()
        @rows_key = rows_key
        @cursor = cursor
        update(result)
        update(page_with_rows(fetch(rows_key).length))
      end

      def fit(limit)
        rows = fetch(@rows_key)
        first = 1
        last = rows.length
        best = nil
        while first <= last
          size = (first + last) / 2
          encoded = page_with_rows(size).to_json
          if yield(encoded) <= limit
            best = encoded
            first = size + 1
          else
            last = size - 1
          end
        end
        return best if best

        error = { error: I18n.t("discourse_ai.ai_bot.topic_read.result_too_large") }
        if @rows_key == :posts && rows.first
          retry_result = error.merge(post_id: rows.first.fetch(:id)).to_json
          return retry_result if yield(retry_result) <= limit
        end
        error.to_json
      end

      private

      def page_with_rows(count)
        rows = fetch(@rows_key)
        kept = rows.first(count)
        meta = fetch(:meta).merge(returned: count)
        if count < rows.size
          meta[:truncated] = true
          meta[:has_more] = true if @cursor
          meta[:omitted_post_ids] = rows.drop(count).pluck(:id) if !@cursor && @rows_key == :posts
        end
        if @cursor
          meta.delete(@cursor)
          if kept.present? && (meta[:has_more] || meta[:page_was_full])
            post_number = kept.last.fetch(:post_number)
            meta[@cursor] = @cursor == :next_post_number ? post_number + 1 : post_number
          end
        end
        to_h.merge(@rows_key => kept, :meta => meta)
      end
    end
  end
end
