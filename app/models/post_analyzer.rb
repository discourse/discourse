# frozen_string_literal: true

class PostAnalyzer
  MEDIA_ONEBOX_ENGINES = [
    Onebox::Engine::ImageOnebox,
    Onebox::Engine::VideoOnebox,
    Onebox::Engine::AudioOnebox,
  ]

  COSMETIC_MEDIA_ATTRIBUTES = %w[alt role title width height]

  def self.embedded_media(fragment)
    doc = fragment.dup
    doc.css("aside.onebox").remove

    rendered =
      doc
        .css("img, video, audio, .video-placeholder-container")
        .reject { |node| node.classes.intersect?(Post.allowed_image_classes) }
    pending =
      doc.css("a.onebox").select { |link| link.at_css("img").nil? && media_onebox?(link["href"]) }

    rendered + pending
  end

  def self.embedded_media_count(fragment)
    embedded_media(fragment).size
  end

  def self.embedded_media_keys(fragment)
    embedded_media(fragment).map do |node|
      node = node.parent if node.parent&.name == "picture"
      node = node.ancestors("a.onebox").first || node
      node = node.dup
      node
        .xpath("descendant-or-self::*")
        .each do |element|
          COSMETIC_MEDIA_ATTRIBUTES.each { |attribute| element.remove_attribute(attribute) }
        end
      node.to_html
    end
  end

  def self.media_onebox?(url)
    return false if url.blank?

    uri = URI(url)

    if route = Discourse.route_for(uri)
      extension = File.extname(uri.path)
      return(
        route[:controller] == "uploads" &&
          (extension.match?(Oneboxer::VIDEO_REGEX) || extension.match?(Oneboxer::AUDIO_REGEX))
      )
    end

    MEDIA_ONEBOX_ENGINES.any? { |engine| engine === uri }
  rescue URI::Error
    false
  end

  def self.unvalidated_media?(onebox, url)
    return false if onebox.blank? || media_onebox?(url)

    embedded_media_count(Nokogiri::HTML5.fragment(onebox)).positive?
  end

  def initialize(raw, topic_id)
    @raw = raw
    @topic_id = topic_id
    @onebox_urls = []
    @found_oneboxes = false
  end

  def found_oneboxes?
    @found_oneboxes
  end

  def has_oneboxes?
    return false if @raw.blank?

    cooked
    found_oneboxes?
  end

  # What we use to cook posts
  def cook(raw, opts = {})
    cook_method = opts[:cook_method]
    return raw if cook_method == Post.cook_methods[:raw_html]

    if cook_method == Post.cook_methods[:email]
      cooked = EmailCook.new(raw).cook(opts)
    else
      cooked = PrettyText.cook(raw, opts)
    end

    result =
      Oneboxer.apply(
        cooked,
        extra_paths: ".#{Oneboxer::INLINE_ONEBOX_LOADING_CSS_CLASS}",
        limit: SiteSetting.max_oneboxes_per_post,
      ) do |url, element|
        if opts[:invalidate_oneboxes]
          Oneboxer.invalidate(url)
          InlineOneboxer.invalidate(url)
        end
        next if element["class"] != Oneboxer::ONEBOX_CSS_CLASS
        @onebox_urls << url
        onebox = Oneboxer.cached_onebox(url)
        onebox = nil if block_given? && !yield(url, onebox, element.ancestors.last)
        @found_oneboxes = true if onebox.present?
        onebox
      end

    if result.changed?
      PrettyText.sanitize_hotlinked_media(result.doc)
      cooked = result.to_html
    end

    cooked
  end

  # How many images are present in the post
  def embedded_media_count
    return 0 if @raw.blank?

    self.class.embedded_media_count(Nokogiri::HTML5.fragment(cooked))
  end

  def embedded_media_keys
    return [] if @raw.blank?

    self.class.embedded_media_keys(
      Nokogiri::HTML5.fragment(cook(@raw, topic_id: @topic_id) { false }),
    )
  end

  # How many attachments are present in the post
  def attachment_count
    return 0 if @raw.blank?

    attachments =
      cooked_without_oneboxes.css("a.attachment[href^=\"#{Discourse.store.absolute_base_url}\"]")
    attachments +=
      cooked_without_oneboxes.css(
        "a.attachment[href^=\"#{Discourse.store.relative_base_url}\"]",
      ) if Discourse.store.internal?
    attachments.count
  end

  def raw_mentions
    return [] if @raw.blank?
    return @raw_mentions if @raw_mentions.present?
    @raw_mentions = PrettyText.extract_mentions(cooked_stripped)
  end

  # from rack ... compat with ruby 2.2
  def self.parse_uri_rfc2396(uri)
    @parser ||= defined?(URI::RFC2396_Parser) ? URI::RFC2396_Parser.new : URI
    @parser.parse(uri)
  end

  # Count how many hosts are linked in the post
  def linked_hosts
    all_links = raw_links + @onebox_urls

    return {} if all_links.blank?
    return @linked_hosts if @linked_hosts.present?

    @linked_hosts = {}

    all_links.each do |u|
      uri = self.class.parse_uri_rfc2396(u)
      host = uri.host
      @linked_hosts[host] ||= 1 unless host.nil?
    rescue URI::Error
      # An invalid URI does not count as a host
      next
    end

    @linked_hosts
  end

  # Returns an array of all links in a post excluding mentions
  def raw_links
    return [] if @raw.blank?
    return @raw_links if @raw_links.present?

    @raw_links = []
    cooked_without_oneboxes
      .css("a")
      .each do |l|
        # Don't include @mentions in the link count
        next if link_is_a_mention?(l)
        # Don't include heading anchor in the link count
        next if link_is_an_anchor?(l)
        # Don't include hashtags in the link count
        next if link_is_a_hashtag?(l)
        next if link_is_a_quote_title?(l)
        @raw_links << l["href"].to_s
      end

    @raw_links
  end

  # How many links are present in the post
  def link_count
    raw_links.size + @onebox_urls.size
  end

  def cooked_stripped
    @cooked_stripped ||= PostStripper.strip(cooked_without_oneboxes.dup)
  end

  private

  def cooked_without_oneboxes
    @cooked_without_oneboxes ||=
      Nokogiri::HTML5.fragment(cooked).tap { |doc| doc.css(".onebox").remove }
  end

  def cooked
    @cooked ||= cook(@raw, topic_id: @topic_id)
  end

  def link_is_a_mention?(l)
    l["class"].to_s["mention"] &&
      l["href"].to_s.start_with?(
        "#{Discourse.base_path}/u/",
        "#{Discourse.base_path}/users/",
        "#{Discourse.base_path}/groups/",
      )
  end

  def link_is_a_quote_title?(l)
    title = l.parent
    return false if !title.element? || !title.classes.include?("title")

    quote = title.parent
    quote.name == PostStripper::QUOTE_TAG && quote.classes.include?(PostStripper::QUOTE_CLASS) &&
      l["href"].to_s.start_with?("#{Discourse.base_url}/t/", "#{Discourse.base_path}/t/")
  end

  def link_is_an_anchor?(l)
    l["class"].to_s["anchor"] && l["href"].to_s.start_with?("#")
  end

  def link_is_a_hashtag?(l)
    href = l["href"].to_s
    l["class"].to_s["hashtag"] &&
      (
        href.start_with?("#{Discourse.base_path}/c/") ||
          href.start_with?("#{Discourse.base_path}/tag/")
      )
  end
end
