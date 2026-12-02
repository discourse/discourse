# frozen_string_literal: true

module Boards
  class CardNotesProcessor
    include ::CookedProcessorMixin

    # Each preview is an outbound fetch, and card saves aren't rate limited like post edits.
    MAX_PREVIEWS = 5

    PREVIEW_CLASSES = [Oneboxer::ONEBOX_CSS_CLASS, Oneboxer::INLINE_ONEBOX_LOADING_CSS_CLASS]

    # No @model or @category_id, so previews never use the editor's own access to
    # this site's content. Admin-configured onebox credentials still apply, as in posts.
    def initialize(card)
      @opts = {}
      @previous_cooked = card.cooked_notes.to_s
      @doc = Loofah.html5_fragment(@previous_cooked)
    end

    def run!
      limit_previews
      post_process_oneboxes
    end

    private

    # Same-site previews would freeze content into the notes that can later become
    # private, so those links stay plain and are never fetched.
    def limit_previews
      external_previews = 0

      @doc
        .css(PREVIEW_CLASSES.map { |klass| "a.#{klass}" }.join(", "))
        .each do |link|
          if same_site?(link["href"]) || external_previews >= MAX_PREVIEWS
            PREVIEW_CLASSES.each { |klass| link.remove_class(klass) }
          else
            external_previews += 1
          end
        end
    end

    def same_site?(url)
      host = URI(url.to_s).host
      host.blank? || host.casecmp?(Discourse.current_hostname)
    rescue URI::Error
      true
    end
  end
end
