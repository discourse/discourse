# frozen_string_literal: true

module DiscourseEvents
  module Livestream
    # Keep the invitation on the source post. A copied public URL must never resolve
    # another topic's credentials, even when PostMover copies the post's custom fields.
    module ProtectedZoomLink
      KEY = "discourse_events_zoom_link"

      def self.public_url(topic_id)
        "#{Discourse.base_url}/t/-/#{topic_id}/zoom"
      end

      def self.protect!(post)
        if post.raw&.match?(/zoom\.us/i) && post.raw.match?(Events::Parser::EVENT_MARKER)
          changes = replace_invite!(post)
          return changes if changes
        end

        return unless post.raw_in_database&.include?("/zoom")

        url = public_url(post.topic_id)
        return if post.raw_in_database.exclude?(url)

        if !post.raw&.include?(url)
          post.event_zoom_link&.mark_for_destruction
        elsif post.event_zoom_link
          raw_event = Events::Parser.extract_events(post).first
          if raw_event.nil?
            post.event_zoom_link.mark_for_destruction
          elsif raw_event[:"registration-form-id"].blank?
            restore_invite!(post, raw_event, url)
          elsif post.raw.match?(/zoom\.us/i)
            post.raw = redact(post.raw, post)
          end
        end
        nil
      end

      def self.replace_invite!(post)
        raw_event = Events::Parser.extract_events(post).first
        return unless raw_event && raw_event[:"registration-form-id"].present?
        return unless raw_event[:livestream]&.downcase == "true"

        link = raw_event[:location].presence || raw_event[:url]
        return unless ZoomUrlParser.zoom_url?(link)

        replacement = public_url(post.topic_id)
        changes = {}
        %i[location url].each do |field|
          changes[field] = replacement if ZoomUrlParser.zoom_url?(raw_event[field])
        end
        (post.event_zoom_link || post.build_event_zoom_link).value = link
        post.raw = redact(rewrite_event(post, changes), post)
        # PostCreator cooks new posts after it assigns their post number.
        post.cooked = nil if post.new_record?
        redact_history!(post) if post.persisted?
        changes
      end

      def self.restore_invite!(post, raw_event, url)
        link = post.event_zoom_link.value
        changes = {}
        %i[location url].each { |field| changes[field] = link if raw_event[field] == url }
        post.raw = rewrite_event(post, changes) if changes.any?
        post.event_zoom_link.mark_for_destruction
      end

      def self.rewrite_event(post, changes)
        BbcodeRewriter.new(
          post.raw,
          tag: "event",
          selector: "div.discourse-post-event",
          cook_options: {
            topic_id: post.topic_id,
            user_id: post.user_id,
          },
        ).rewrite(changes)
      end

      def self.redact_history!(post)
        post
          .post_revisions
          .where("modifications ILIKE '%zoom.us%'")
          .find_each do |revision|
            redact_revision!(revision, post)
            if revision.modifications_changed?
              revision.update_columns(modifications: revision.modifications)
            end
          end
        post
          .localizations
          .where("raw ILIKE '%zoom.us%' OR cooked ILIKE '%zoom.us%'")
          .find_each do |translation|
            translation.update_columns(
              raw: redact(translation.raw, post),
              cooked: redact(translation.cooked, post),
            )
          end
      end

      def self.redact_revision!(revision, post)
        %w[raw cooked].each do |field|
          revision.modifications[field]&.map! { |text| redact(text, post) }
        end
      end

      def self.redact(text, post)
        return text unless text&.match?(/zoom\.us/i)

        meeting = ZoomUrlParser.parse(post.event_zoom_link.value).fetch(:meeting_number)
        text.gsub(%r{https://[^\s"'<>()\[\]]+}i) do |url|
          if ZoomUrlParser.parse(url)&.dig(:meeting_number) == meeting
            public_url(post.topic_id)
          else
            url
          end
        end
      end
    end
  end
end
