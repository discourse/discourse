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

      def has_poster?(video: 1)
        all(SELECTOR, minimum: video)[video - 1].has_css?("#{SELECTOR}__poster-button")
      end

      def has_focused_video_in_view?(video: 1)
        page.evaluate_script(<<~JS)
          new Promise((resolve) => {
            const deadline = Date.now() + #{Capybara.default_max_wait_time * 1000};
            const check = () => {
              const video = document
                .querySelectorAll("#{SELECTOR}")[#{video - 1}]
                ?.querySelector("video");
              const { top, bottom } = video?.getBoundingClientRect() ?? {};

              if (video === document.activeElement && top >= 0 && bottom <= window.innerHeight) {
                resolve(true);
              } else if (Date.now() > deadline) {
                resolve(false);
              } else {
                setTimeout(check, 50);
              }
            };
            check();
          })
        JS
      end

      # Playback that began earlier and has since reached the time does not count.
      def has_started_at?(seconds, video: 1)
        page.evaluate_script(<<~JS)
          new Promise((resolve) => {
            const deadline = Date.now() + #{Capybara.default_max_wait_time * 1000};
            const check = () => {
              const video = document
                .querySelectorAll("#{SELECTOR}")[#{video - 1}]
                ?.querySelector("video");
              const startedAtTime =
                video?.readyState >= 1 &&
                video.currentTime >= #{seconds} &&
                (video.played.length === 0 || video.played.start(0) >= #{seconds} - 0.25);

              if (startedAtTime) {
                resolve(true);
              } else if (Date.now() > deadline) {
                resolve(false);
              } else {
                setTimeout(check, 50);
              }
            };
            check();
          })
        JS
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
