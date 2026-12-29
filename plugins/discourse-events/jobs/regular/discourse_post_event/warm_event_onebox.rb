# frozen_string_literal: true

module Jobs
  # Stores the onebox of one of an event's links on the event, so the event card
  # keeps its embed once the onebox cache expires.
  class WarmEventOnebox < ::Jobs::Base
    # A failed onebox stays cached for a minute; retrying sooner reads that back.
    # The later ones outlast a provider throttling a burst of fetches.
    RETRY_DELAYS = [2.minutes, 10.minutes, 1.hour, 6.hours, 1.day]

    def execute(args)
      url = args[:url]
      # A link to this site oneboxes from live data that a stored copy would outlast.
      return if url.blank? || !Oneboxer.external_url?(url)

      event = DiscourseEvents::Events::Event.find_by(id: args[:event_id])
      return if event.blank? || link(event) != url

      # Read first, so a setting changed during the fetch leaves the copy stale.
      policy = DiscourseEvents::Events::StoredOneboxPolicy.digest
      # The onebox cache is shared across most of those settings, so a cached
      # copy could predate the policy it would be stored under.
      html = Oneboxer.onebox(url, invalidate_oneboxes: true)
      return retry_later(args) if html.blank?

      change = store(event, url, html, policy)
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
    def store(event, url, html, policy)
      event.with_lock do
        next if link(event) != url

        stored = event.stored_onebox(column, url)
        next if stored == html

        event.update_columns(column => html, :"#{column}_url" => url, :"#{column}_policy" => policy)
        stored.blank? ? :added : :changed
      end
    end

    def retry_later(args)
      attempt = args[:attempt].to_i
      delay = RETRY_DELAYS[attempt]
      return if delay.blank?

      Jobs.enqueue_in(
        delay,
        self.class.name.demodulize.underscore.to_sym,
        event_id: args[:event_id],
        url: args[:url],
        attempt: attempt + 1,
      )
    end
  end
end
