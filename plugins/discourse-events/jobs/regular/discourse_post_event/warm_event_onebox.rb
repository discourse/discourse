# frozen_string_literal: true

module Jobs
  # Stores the onebox of one of an event's links on the event, so the event card
  # keeps its embed once the onebox cache expires.
  class WarmEventOnebox < ::Jobs::Base
    MAX_ATTEMPTS = 5
    # A failed onebox stays cached for a minute; retrying sooner reads that back.
    RETRY_DELAY = 2.minutes

    def execute(args)
      url = args[:url]
      # A link to this site oneboxes from live data that a stored copy would outlast.
      return if url.blank? || !Oneboxer.external_url?(url)

      event = DiscourseEvents::Events::Event.find_by(id: args[:event_id])
      return if event.blank? || link(event) != url

      html = Oneboxer.onebox(url, invalidate_oneboxes: args[:refresh].present?)
      return retry_later(args) if html.blank?

      change = store(event, url, html)
      return if change.blank? || event.post.blank?

      event.publish_update!
      # An open topic builds the card from the post, which has no embed yet.
      event.post.publish_change_to_clients!(:revised) if change == :added
    end

    private

    def link(event)
      raise NotImplementedError
    end

    def column
      raise NotImplementedError
    end

    # The link can change while the fetch is in flight; the lock keeps an older
    # job from overwriting what the job for the new link stored.
    def store(event, url, html)
      url_column = :"#{column}_url"

      event.with_lock do
        next if link(event) != url

        stored = event[url_column] == url ? event[column] : nil
        next if stored == html

        event.update_columns(column => html, url_column => url)
        stored.blank? ? :added : :changed
      end
    end

    def retry_later(args)
      attempt = args[:attempt].to_i + 1
      return if attempt >= MAX_ATTEMPTS

      Jobs.enqueue_in(
        RETRY_DELAY * attempt,
        self.class.name.demodulize.underscore.to_sym,
        event_id: args[:event_id],
        url: args[:url],
        attempt:,
      )
    end
  end
end
