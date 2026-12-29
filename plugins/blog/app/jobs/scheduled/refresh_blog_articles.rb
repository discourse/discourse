# frozen_string_literal: true

module ::Jobs
  class RefreshBlogArticles < ::Jobs::Scheduled
    every 1.hour

    def execute(args)
      return unless UpcomingChanges.enabled?(:blog_enabled)

      Blog::Publication.refresh_rebaked!
    end
  end
end
