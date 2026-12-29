# frozen_string_literal: true

module Onebox
  module Engine
    module JSON
      private

      def raw(http_headers = {})
        @raw ||= ::MultiJson.load(Onebox::Helpers.fetch_response(url, headers: http_headers.dup))
      end
    end
  end
end
