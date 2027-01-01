# frozen_string_literal: true

module DiscourseAi
  module Translation
    class VerboseLogger
      def self.log(message, opts = { level: :warn })
        if SiteSetting.ai_translation_verbose_logs
          Rails.logger.public_send(opts[:level], "DiscourseAi::Translation: #{message}")
        end
      end
    end
  end
end
