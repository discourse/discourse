# frozen_string_literal: true

class PostAnalyzer
  MEDIA_ONEBOX_ENGINES = [
    Onebox::Engine::ImageOnebox,
    Onebox::Engine::VideoOnebox,
    Onebox::Engine::AudioOnebox,
  ]

  COSMETIC_MEDIA_ATTRIBUTES = %w[alt role title width height]

  ONEBOX_CLASS = "nokogiri-builtin:css-class(@class, 'onebox')"
  ONEBOX_LINKS = "descendant::*[local-name() = 'a' and #{ONEBOX_CLASS}]"
  EXCLUDED_ELEMENTS =
    "descendant::*[(local-name() = 'aside' and #{ONEBOX_CLASS}) or nokogiri-builtin:css-class(@class, 'elided')]"
  RENDERED_MEDIA =
    "descendant::*[local-name() = 'img' or local-name() = 'video' or local-name() = 'audio' or nokogiri-builtin:css-class(@class, 'video-placeholder-container')]"
  private_constant :ONEBOX_CLASS, :ONEBOX_LINKS, :EXCLUDED_ELEMENTS, :RENDERED_MEDIA

  def self.extract_embedded_media!(doc)
    doc.xpath(EXCLUDED_ELEMENTS).remove

    rendered =
      doc
        .xpath(RENDERED_MEDIA)
        .reject { |node| node.classes.intersect?(Post.allowed_image_classes) }
    pending =
      doc
        .xpath(ONEBOX_LINKS)
        .select { |link| link.at_css("img").nil? && media_onebox?(link["href"]) }

    rendered + pending
  end
  private_class_method :extract_embedded_media!

  def self.embedded_media_count(fragment)
    extract_embedded_media!(fragment.dup).size
  end

  def self.embedded_media_keys(fragment)
    doc = fragment.dup
    media = extract_embedded_media!(doc)
    COSMETIC_MEDIA_ATTRIBUTES.each do |name|
      doc.xpath("descendant::*[@*[local-name() = '#{name}']]").remove_attr(name)
    end

    containers = media.map { |node| node.parent.name == "picture" ? node.parent : node }.to_set
    containers.merge(doc.xpath(ONEBOX_LINKS))

    keys = {}
    doc
      .xpath("descendant::*")
      .each do |container|
        next if containers.exclude?(container) || keys.key?(container)

        copy = container.dup
        xml = copy.to_xml(save_with: Nokogiri::XML::Node::SaveOptions::AS_XML)
        key = Digest::SHA256.hexdigest("#{copy.to_html}\0#{xml}")
        container.xpath("descendant-or-self::*").each { |node| keys[node] = key }
      end

    media.map { |node| keys[node] }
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

  def initialize(raw, topic_id, cook_options = nil)
    @raw = raw
    @cook_options = cook_options || { topic_id: }
    @topic_id = topic_id
    @onebox_urls = []
    @found_oneboxes = false
  end

  def found_oneboxes?
    @found_oneboxes
  end

  def has_oneboxes?
    return false if @raw.blank?

    cooked_stripped
    found_oneboxes?
  end

  def cooks_for?(topic_id:, user_id:)
    @cook_options[:topic_id] == topic_id && @cook_options[:user_id] == user_id &&
      @cook_options[:hashtag_user_ids] == [user_id]
  end

  # What we use to cook posts
  def cook(raw, opts = {}, &)
    reuse = opts.delete(:reuse)
    same_input = raw == @raw && opts == @cook_options
    cook_method = opts[:cook_method]
    return raw if cook_method == Post.cook_methods[:raw_html]

    if cook_method == Post.cook_methods[:email]
      cooked = EmailCook.new(raw).cook(opts)
    elsif reuse && same_input
      cooked = cooked_without_oneboxes
      @cooked_without_oneboxes = nil
    else
      cooked = PrettyText.cook(raw, opts)

      if same_input
        @cooked_without_oneboxes = cooked
        @docs_without_oneboxes&.delete(nil)
      end
    end

    apply_oneboxes(cooked, invalidate: opts[:invalidate_oneboxes], &)
  end

  def cooked_without_oneboxes
    @cooked_without_oneboxes ||= PrettyText.cook(@raw, @cook_options)
  end

  def doc_without_oneboxes(options = nil)
    @docs_without_oneboxes ||= {}
    @docs_without_oneboxes[options] ||= Nokogiri::HTML5.fragment(
      options ? PrettyText.cook(@raw, options) : cooked_without_oneboxes,
    )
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
      cooked_stripped.css("a.attachment[href^=\"#{Discourse.store.absolute_base_url}\"]")
    attachments +=
      cooked_stripped.css(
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
    cooked_stripped
      .css("a")
      .each do |l|
        # Don't include @mentions in the link count
        next if link_is_a_mention?(l)
        # Don't include heading anchor in the link count
        next if link_is_an_anchor?(l)
        # Don't include hashtags in the link count
        next if link_is_a_hashtag?(l)
        @raw_links << l["href"].to_s
      end

    @raw_links
  end

  # How many links are present in the post
  def link_count
    raw_links.size + @onebox_urls.size
  end

  def cooked_stripped
    @cooked_stripped ||= PostStripper.strip(Nokogiri::HTML5.fragment(cooked))
  end

  private

  def cooked
    @cooked ||= apply_oneboxes(cooked_without_oneboxes)
  end

  def apply_oneboxes(cooked, invalidate: false)
    result =
      Oneboxer.apply(
        cooked,
        extra_paths: ".#{Oneboxer::INLINE_ONEBOX_LOADING_CSS_CLASS}",
        limit: SiteSetting.max_oneboxes_per_post,
      ) do |url, element|
        if invalidate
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

  def link_is_a_mention?(l)
    href = l["href"].to_s
    l["class"].to_s["mention"] &&
      (
        href.start_with?("#{Discourse.base_path}/u/") ||
          href.start_with?("#{Discourse.base_path}/users/")
      )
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
