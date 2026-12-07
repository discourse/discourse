# frozen_string_literal: true

module Jobs
  class RedactLegacyEventRegistrationEmails < ::Jobs::Onceoff
    def execute_onceoff(_args)
      DiscourseEvents::Events::Registration
        .where.not(report_post_id: nil)
        .select(:id, :report_post_id, :email, :created_at)
        .find_each { |registration| redact_post(registration) }
    end

    private

    def redact_post(registration)
      post =
        Post.with_deleted.find_by(
          id: registration.report_post_id,
          user_id: Discourse.system_user.id,
          topic_id: Topic.with_deleted.private_messages.select(:id),
        )
      return unless post

      # Match the generated metadata line, leaving addresses typed into answers alone.
      line =
        /^[ ]*Email: #{Regexp.escape(registration.email)}\n(?=[ ]*Submitted at: #{Regexp.escape(registration.created_at.utc.iso8601)})/
      post.with_lock do
        post.topic = Topic.with_deleted.find(post.topic_id)
        raw = post.raw.sub(line, "")
        if raw != post.raw || post.cooked.match?(line)
          post.update_columns(raw:, cooked: post.cook(raw, topic_id: post.topic_id))
          post.sync_first_post_caches
          SearchIndexer.index(post, force: true)
        end
        post.revisions.find_each do |revision|
          modifications = revision.modifications.deep_dup
          %w[raw cooked].each { |key| modifications[key]&.map! { |value| value&.sub(line, "") } }
          if modifications != revision.modifications
            revision.update_column(:modifications, modifications)
          end
        end
      end
    end
  end

  # Sidekiq may still have the previous job name queued during deployment.
  RedactEventRegistrationReportEmails = RedactLegacyEventRegistrationEmails
end
