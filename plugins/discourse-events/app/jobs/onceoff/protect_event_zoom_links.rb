# frozen_string_literal: true

module Jobs
  class ProtectEventZoomLinks < ::Jobs::Onceoff
    def execute_onceoff(args)
      DiscourseEvents::Events::Event
        .with_library_form
        .where(livestream: true)
        .find_each do |event|
          unless DiscourseEvents::Livestream::ZoomUrlParser.zoom_url?(event.public_livestream_url)
            next
          end

          post = Post.with_deleted.find_by(id: event.id)
          next unless post
          post.with_lock do
            changes = DiscourseEvents::Livestream::ProtectedZoomLink.protect!(post)
            next if !changes
            post.save!(validate: false, touch: false)
            changes[:description] = DiscourseEvents::Livestream::ProtectedZoomLink.redact(
              event.description,
              post,
            ) if event.description.present?
            event.update_columns(changes)
          end
        end
    end
  end
end
