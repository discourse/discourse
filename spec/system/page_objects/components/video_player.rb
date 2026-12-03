# frozen_string_literal: true

module PageObjects
  module Components
    class VideoPlayer < PageObjects::Components::Base
      SELECTOR = ".discourse-video-player"

      def has_processing_notice?(text)
        has_css?("#{SELECTOR}__processing-notice", text: text)
      end

      def has_no_processing_notice?
        has_no_css?("#{SELECTOR}__processing-notice")
      end

      def has_processing_card?(text)
        has_css?("#{SELECTOR}__status-card", text: text)
      end

      def play
        find("#{SELECTOR}__poster-button").click
        self
      end

      def has_video_loaded?
        has_css?("#{SELECTOR}__video") &&
          page.evaluate_script(
            "new Promise((resolve) => {
              const video = document.querySelector('#{SELECTOR}__video');
              if (video.readyState >= 1) { return resolve(true); }
              video.addEventListener('loadedmetadata', () => resolve(true), { once: true });
              video.addEventListener('error', () => resolve(false), { once: true });
            })",
          )
      end
    end
  end
end
