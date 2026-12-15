# frozen_string_literal: true

module ::Blog
  module TopicEmbedExtension
    def import_remote(url, opts = nil)
      return if DiscussionEmbedding.blog_page?(url)
      super
    end
  end
end
