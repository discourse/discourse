# frozen_string_literal: true

module Blog
  # The blog's segment of the core anonymous cache key. Core already keys on host, URL and
  # request variants; this adds what lets blog entries be expired without touching the forum's.
  module AnonymousResponses
    GENERATION_KEY = "blog:anonymous-response-generation"
    KEYED_BLOG_ENV = "blog.anonymous_cache.keyed_blog"

    # Old entries become unreachable and lapse with the core one-minute TTL.
    def self.expire!
      Discourse.redis.set(GENERATION_KEY, SecureRandom.hex(16))
    end

    def self.cache_key(request)
      request.env.delete(KEYED_BLOG_ENV)
      return unless Configuration.public_enabled? && eligible_request?(request)
      blog = Configuration.blog_for(request)
      return unless blog&.published?

      # The versioned blog stops a process with stale in-memory configuration filling current entries.
      request.env[KEYED_BLOG_ENV] = blog.cache_key_with_version
      "#{Discourse.redis.get(GENERATION_KEY)}:#{request.env[KEYED_BLOG_ENV]}:#{SiteSetting.enable_names?}"
    end

    # Core picks the key before routing, which can resolve a path differently, so only store
    # responses whose key carries the segment of the blog that rendered them.
    def self.keyed_for?(request, blog)
      keyed_blog = request.env[KEYED_BLOG_ENV]
      keyed_blog.present? && keyed_blog == blog&.cache_key_with_version
    end

    def self.eligible_request?(request)
      request.query_string.empty? && request.content_type.blank? &&
        request.cookies["theme_ids"].blank? && request.cookies["authentication_data"].blank? &&
        !Configuration.asset_path?(request.path_info)
    end
    private_class_method :eligible_request?
  end
end
