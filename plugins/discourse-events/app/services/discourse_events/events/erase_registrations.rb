# frozen_string_literal: true

module DiscourseEvents
  module Events
    class EraseRegistrations
      def self.call(user_id, through: nil)
        registrations = Registration.where(user_id:)
        links = PostCustomField.where(name: Registration::REPORT_USER_FIELD, value: user_id.to_s)
        if through
          registrations = registrations.where(created_at: ..through)
          links = links.where(created_at: ..through)
        end

        Registration.transaction do
          # Report workers lock the event before its registrations.
          reported_event_ids =
            Event
              .where(id: registrations.select(:event_id))
              .order(:id)
              .lock
              .pluck(:id, :registration_topic_id)
              .filter_map { |id, topic_id| id if topic_id }
          report_by_registration =
            registrations
              .order(:id)
              .lock
              .pluck(:id, :report_post_id, :withdrawal_post_id)
              .to_h { |id, *post_ids| [id, post_ids] }
          reports = Post.with_deleted
          reports
            .where(id: report_by_registration.values.flatten.compact)
            .or(reports.where(id: links.select(:post_id)))
            .find_each { |post| redact_report(post) }
          registrations.where(id: report_by_registration.keys).delete_all
          links.delete_all
          Event.where(id: reported_event_ids).update_all(registration_summary_pending: true)
          DB.after_commit { reported_event_ids.each { |id| Registration.enqueue_report_for(id) } }
        end
      end

      def self.redact_report(post)
        post.with_lock do
          raw = I18n.t("event_registration.submission_erased", locale: SiteSetting.default_locale)
          if post.action_code.present?
            PostCustomField.where(
              post_id: post.id,
              name: %w[action_code_who action_code_path],
            ).delete_all
            post.update_column(:action_code, "event_registration_withdrawal_erased")
            raw = ""
          end
          now = Time.current
          # Include trashed PMs: their excerpts and search entries could be restored later.
          post.topic = Topic.with_deleted.find_by(id: post.topic_id)
          PostRevision.where(post_id: post.id).delete_all
          post.localizations.destroy_all
          post.update_columns(
            raw:,
            cooked: post.cook(raw, topic_id: post.topic_id),
            version: 1,
            public_version: 1,
            last_version_at: now,
            updated_at: now,
            edit_reason: nil,
          )
          post.sync_first_post_caches
          SearchIndexer.index(post, force: true)
        end
      end

      private_class_method :redact_report
    end
  end
end
