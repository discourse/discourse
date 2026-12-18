# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class FrontendVersion
      InvalidVersion = Class.new(Error)

      HANDLER_PATH = "frontend/discourse/app/data/handlers/json-api.ts"
      VERSION_PATTERN = /^export const JSON_API_VERSION = "(\d{4}-\d{2}-\d{2})";$/
      private_constant :HANDLER_PATH, :VERSION_PATTERN

      def initialize(core_root:)
        @path = Pathname(core_root).join(HANDLER_PATH)
      end

      def version
        date = pinned_date
        Timeline.resolve(date)
      rescue ApiVersion::Refusal => refusal
        raise InvalidVersion, "#{path} pins #{date}: #{refusal.detail}"
      end

      def edition = Edition.for(version)

      private

      attr_reader :path

      def pinned_date
        dates = path.read.scan(VERSION_PATTERN).flatten
        return dates.first if dates.one?

        raise InvalidVersion,
              "Expected exactly one JSON_API_VERSION declaration in #{path}, found #{dates.size}."
      end
    end
  end
end
