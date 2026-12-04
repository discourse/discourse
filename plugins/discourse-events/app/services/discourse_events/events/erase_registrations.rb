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

        event_ids = []
        Registration.transaction do
          # Wait for any in-flight report to commit its post and registration link.
          report_by_registration =
            registrations
              .order(:id)
              .lock
              .pluck(:id, :report_post_id, :withdrawal_post_id)
              .to_h { |id, *post_ids| [id, post_ids] }
          reports = Post.with_deleted.where(user_id: Discourse.system_user.id)
          reports
            .where(id: report_by_registration.values.flatten.compact)
            .or(reports.where(id: links.select(:post_id)))
            .find_each { |post| redact_report(post) }
          erased = registrations.where(id: report_by_registration.keys)
          event_ids = erased.distinct.pluck(:event_id)
          erased.delete_all
          links.delete_all
        end
        event_ids.each { |event_id| Registration.enqueue_report_for(event_id) }
      end

      def self.redact_report(post)
        return redact_withdrawal(post) if post.action_code.present?
        post.with_lock do
          raw = I18n.t("event_registration.submission_erased", locale: SiteSetting.default_locale)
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

      def self.redact_withdrawal(post)
        post.with_lock do
          PostCustomField.where(
            post_id: post.id,
            name: %w[action_code_who action_code_path],
          ).delete_all
          post.update_columns(action_code: "event_registration_withdrawal_erased")
        end
      end
      private_class_method :redact_report, :redact_withdrawal
    end
  end
end
