# frozen_string_literal: true

module Jobs
  class FixDsaNoticePosts < ::Jobs::Onceoff
    def execute_onceoff(_args)
      Dsa::Notice.includes(:post).find_each { |notice| rewrite_post(notice) }
    end

    private

    def rewrite_post(notice)
      post = notice.post
      return if post.blank?

      raw = notice.summary
      return if post.raw == raw

      rewritten =
        post.with_lock do
          next false if post.version > 1 || post.last_editor_id != post.user_id

          post.raw = raw
          post.save!(validate: false)
        end

      post.sync_first_post_caches if rewritten
    end
  end
end
