# frozen_string_literal: true

class InlineOneboxer
  MIN_TITLE_LENGTH = 2
  MAX_TITLE_LENGTH = 500

  def initialize(urls, opts = nil)
    @urls = urls
    @opts = opts || {}
  end

  def process
    @urls.map { |url| InlineOneboxer.lookup(url, @opts) }.compact
  end

  def self.invalidate(url)
    Discourse.cache.delete(cache_key(url))
    Discourse.cache.delete(cache_key(url, external_only: true))
  end

  def self.cache_lookup(url)
    Discourse.cache.read(cache_key(url))
  end

  def self.local_handlers
    @local_handlers ||= {}
  end

  def self.register_local_handler(controller, &handler)
    local_handlers[controller] = handler
  end

  def self.lookup(url, opts = nil)
    opts ||= {}
    opts = opts.with_indifferent_access
    external_only = opts[:external_only]
    return if external_only && !Oneboxer.external_url?(url)

    unless opts[:skip_cache] || opts[:invalidate]
      cached = Discourse.cache.read(cache_key(url, external_only:))
      return cached if cached.present?
    end

    return unless url

    if route = Discourse.route_for(url)
      if route[:controller] == "topics"
        if topic = Oneboxer.local_topic(url, route, opts)
          opts[:skip_cache] = true
          post_number = [route[:post_number].to_i, topic.highest_post_number].min
          if post_number > 1
            opts[:post_number] = post_number
            opts[:post_author] = post_author_for_title(topic, post_number)
          end
          return onebox_for(url, topic.title, opts)
        else
          # not permitted to see topic
          return nil
        end
      elsif handler = local_handlers[route[:controller]]
        return handler.call(url, route)
      end
    end

    always_allow = SiteSetting.enable_inline_onebox_on_all_domains
    allowed_domains =
      HostnameNormalizer.normalize_list(
        SiteSetting.allowed_inline_onebox_domains,
      ) unless always_allow

    return nil unless always_allow || allowed_domains

    uri =
      begin
        URI(url)
      rescue URI::Error
        nil
      end

    return nil if uri.blank? || uri.hostname.blank?

    hostname = HostnameNormalizer.normalize(uri.hostname)
    return nil unless always_allow || allowed_domains.include?(hostname)
    return nil if Onebox::DomainChecker.is_blocked?(uri.hostname)

    if !external_only && (data = Oneboxer.inline_data_for(url))
      return onebox_for(url, data[:title], opts, css_class: data[:css_class])
    end

    max_redirects = 0 if SiteSetting.block_onebox_on_redirect
    headers = { "Accept-Language" => Oneboxer.accept_language }

    if SiteSetting.inline_onebox_user_agent.present?
      headers["User-Agent"] = SiteSetting.inline_onebox_user_agent
    end

    policy = Oneboxer.method(:external_url?) if external_only
    title =
      FinalDestination.with_url_policy(policy) do
        RetrieveTitle.crawl(
          url,
          max_redirects: max_redirects,
          initial_https_redirect_ignore_limit: SiteSetting.block_onebox_on_redirect,
          headers: headers,
        )
      end
    title = nil if title && title.length < MIN_TITLE_LENGTH

    onebox_for(url, title, opts)
  end

  def self.is_previewing?(user_id)
    Discourse.redis.get(preview_key(user_id)) == "1"
  end

  def self.preview!(user_id)
    Discourse.redis.setex(preview_key(user_id), 1.minute, "1")
  end

  def self.finish_preview!(user_id)
    Discourse.redis.del(preview_key(user_id))
  end

  private

  def self.onebox_for(url, title, opts, css_class: nil)
    title = title && Emoji.gsub_emoji_to_unicode(title)
    title = title.truncate(MAX_TITLE_LENGTH) if title

    if title && opts[:post_number]
      title += " - "
      if opts[:post_author]
        title +=
          I18n.t(
            "inline_oneboxer.topic_page_title_post_number_by_user",
            post_number: opts[:post_number],
            username: opts[:post_author],
          )
      else
        title +=
          I18n.t("inline_oneboxer.topic_page_title_post_number", post_number: opts[:post_number])
      end
    end

    title = title && Emoji.gsub_emoji_to_unicode(title)
    title = WordWatcher.censor_text(title) if title.present?

    onebox = { url: url, title: title }
    onebox[:css_class] = css_class if css_class.present?

    if !opts[:skip_cache]
      ttl = onebox[:title].blank? ? 1.minute : 1.day
      Discourse.cache.write(
        cache_key(url, external_only: opts[:external_only]),
        onebox,
        expires_in: ttl,
      )
    end
    onebox
  end

  def self.cache_key(url, external_only: false)
    scope = "external:" if external_only
    "inline_onebox:#{scope}#{Oneboxer.onebox_locale}:#{url}"
  end

  def self.post_author_for_title(topic, post_number)
    guardian = Guardian.new
    post = topic.posts.find_by(post_number: post_number)
    author = post&.user
    if author && guardian.can_see_post?(post) && post.post_type == Post.types[:regular]
      author.username
    end
  end

  def self.preview_key(user_id)
    "inline-onebox:preview:#{user_id}"
  end
end
