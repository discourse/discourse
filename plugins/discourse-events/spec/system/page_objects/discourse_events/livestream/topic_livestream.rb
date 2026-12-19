# frozen_string_literal: true

module PageObjects
  module Pages
    class TopicLivestream < PageObjects::Pages::Base
      LIVESTREAM_URL = "https://www.youtube.com/live/abc123"
      LIVESTREAM_ONEBOX = "<aside class='livestream-player'>livestream</aside>"

      def register_for_zoom
        click_button(I18n.t("js.discourse_events.livestream.zoom.register_to_join"))
      end

      def has_no_zoom_entry?
        has_no_css?(".discourse-calendar-livestream-zoom-entry")
      end

      def submit_registration
        within(".event-registration") { click_button(I18n.t("js.event_registration.submit")) }
      end

      def has_zoom_frame?
        has_css?(".discourse-calendar-livestream-zoom-page__frame")
      end

      def has_no_zoom_frame?
        has_no_css?(".discourse-calendar-livestream-zoom-page__frame")
      end

      def stub_livestream_onebox
        Oneboxer.stubs(:compute_external_onebox).returns({ onebox: LIVESTREAM_ONEBOX })
      end

      def create_regular_topic(composer, topic_page)
        topic_page.open_new_topic

        composer.fill_title("Creating a regular topic")
        composer.fill_content("The content for my regular topic")
        composer.create
      end

      def create_livestream_event_topic(composer, topic_page, opts = {})
        topic_page.open_new_topic

        opts = {
          location: LIVESTREAM_URL,
          start: 1.day.from_now.strftime("%Y-%m-%d") + " 13:37",
        }.merge!(opts)

        composer.fill_title("Creating a livestream event topic")

        composer.fill_content <<~MD
          [event start="#{opts[:start]}" status="public" livestream="true" location="#{opts[:location]}"]
          [/event]
        MD
        composer.create
      end

      def create_normal_event_topic(composer, topic_page)
        topic_page.open_new_topic

        composer.fill_title("Creating a normal event topic")
        tomorrow = 1.day.from_now.strftime("%Y-%m-%d")
        composer.fill_content <<~MD
          [event start="#{tomorrow} 13:37" status="public"]
          [/event]
        MD
        composer.create
      end
    end
  end
end
