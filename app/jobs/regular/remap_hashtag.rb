# frozen_string_literal: true

module Jobs
  class RemapHashtag < ::Jobs::Base
    sidekiq_options queue: "low"
    cluster_concurrency 1

    def execute(args)
      counts = HashtagRemapper.remap!(args[:remaps])
      return if counts.blank?

      Rails.logger.warn("Remapped hashtags: #{counts.to_json}")
    end
  end
end
