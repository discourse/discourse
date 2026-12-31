# frozen_string_literal: true

class Search
  DIACRITICS = /([\u0300-\u036f]|[\u1AB0-\u1AFF]|[\u1DC0-\u1DFF]|[\u20D0-\u20FF])/
  HIGHLIGHT_CSS_CLASS = "search-highlight"
  MAX_SEARCH_TERM_LENGTH = 500
  MAX_SEARCH_TERM_WORDS = 50

  cattr_accessor :preloaded_topic_custom_fields
  self.preloaded_topic_custom_fields = Set.new

  def self.on_preload(&blk)
    (@preload ||= Set.new) << blk
  end

  def self.preload(results, object)
    @preload.each { |preload| preload.call(results, object) } if @preload
  end

  def self.per_facet
    5
  end

  def self.per_filter
    SiteSetting.search_page_size
  end

  def self.facets
    %w[topic category user private_messages tags all_topics exclude_topics]
  end

  # Patterns that bypass minimum search term length because they
  # produce meaningful results on their own. Note: 't' (in:title) is
  # intentionally excluded - it modifies where to search but still
  # requires actual search terms.
  MIN_LENGTH_BYPASS_PATTERN =
    /\A[lr]\z|order:|category:|categories:|tags?:|before:|after:|status:|user:|group:|badge:|in:|with:|#|@/i

  def self.min_length_bypass?(term)
    return false if term.blank?
    MIN_LENGTH_BYPASS_PATTERN.match?(term)
  end

  def self.ts_config(locale = SiteSetting.default_locale)
    # if adding a text search configuration, you should check PG beforehand:
    # SELECT cfgname FROM pg_ts_config;
    # As an aside, dictionaries can be listed by `\dFd`, the
    # physical locations are in /usr/share/postgresql/<version>/tsearch_data.
    # But it may not appear there based on pg extension configuration.
    # base docker config
    #
    case locale.split("_")[0].to_sym
    when :da
      "danish"
    when :nl
      "dutch"
    when :en
      "english"
    when :fi
      "finnish"
    when :fr
      "french"
    when :de
      "german"
    when :hu
      "hungarian"
    when :it
      "italian"
    when :nb
      "norwegian"
    when :pt
      "portuguese"
    when :ro
      "romanian"
    when :ru
      "russian"
    when :es
      "spanish"
    when :sv
      "swedish"
    when :tr
      "turkish"
    else
      "simple" # use the 'simple' stemmer for other languages
    end
  end

  def self.unaccent(str)
    if SiteSetting.search_ignore_accents
      DB.query("SELECT unaccent(:str)", str: str)[0].unaccent
    else
      str
    end
  end

  def self.wrap_unaccent(expr)
    SiteSetting.search_ignore_accents ? "unaccent(#{expr})" : expr
  end

  def self.segment_chinese?
    %w[zh_TW zh_CN].include?(SiteSetting.default_locale) || SiteSetting.search_tokenize_chinese
  end

  def self.segment_japanese?
    SiteSetting.default_locale == "ja" || SiteSetting.search_tokenize_japanese
  end

  def self.japanese_punctuation_regexp
    # Regexp adapted from https://github.com/6/tiny_segmenter/blob/15a5b825993dfd2c662df3766f232051716bef5b/lib/tiny_segmenter.rb#L7
    @japanese_punctuation_regexp ||=
      Regexp.compile("[-–—―.。・（）()［］｛｝{}【】⟨⟩、､,，،…‥〽「」『』〜~！!：:？?\"'|_＿“”‘’;/⁄／«»]")
  end

  def self.clean_term(term)
    term = term.to_s.dup

    # Removes any zero-width characters from search terms
    term.gsub!(/[\u200B-\u200D\uFEFF]/, "")

    # Replace curly quotes to regular quotes
    term.gsub!(/[\u201c\u201d]/, '"')

    # Replace fancy apostophes to regular apostophes
    term.gsub!(/[\u02b9\u02bb\u02bc\u02bd\u02c8\u2018\u2019\u201b\u2032\uff07]/, "'")

    term
  end

  def self.prepare_data(search_data, purpose = nil)
    data = search_data.dup
    data.force_encoding("UTF-8")
    data = clean_term(data)

    if purpose != :topic && need_segmenting?(data)
      if segment_chinese?
        require "cppjieba_rb" unless defined?(CppjiebaRb)

        segmented_data = []

        # We need to split up the string here because Cppjieba has a bug where text starting with numeric chars will
        # be split into two segments. For example, '123abc' becomes '123' and 'abc' after segmentation.
        data.scan(/(?<chinese>[\p{Han}。,、“”《》…\.:?!;()]+)|([^\p{Han}]+)/) do
          match_data = $LAST_MATCH_INFO

          if match_data[:chinese]
            segments = CppjiebaRb.segment(match_data.to_s, mode: :mix)

            segments = CppjiebaRb.filter_stop_word(segments) if ts_config != "english"

            segments = segments.filter { |s| s.present? }
            segmented_data << segments.join(" ")
          else
            segmented_data << match_data.to_s.squish
          end
        end

        data = segmented_data.join(" ")
      elsif segment_japanese?
        data.gsub!(japanese_punctuation_regexp, " ")
        data = TinyJapaneseSegmenter.segment(data)
        data = data.filter { |s| s.present? }
        data = data.join(" ")
      else
        data.squish!
      end
    end

    if data.include?("http://") || data.include?("https://")
      data.gsub!(URL_TOKEN_REGEXP) do |str|
        if str =~ %r{\A["]?((https?://)[\S]+)["]?\z}
          begin
            uri = URI.parse(Regexp.last_match[1])
            uri.query = nil
            str = uri.to_s
          rescue URI::Error
            # don't fail if uri does not parse
          end
        end

        str
      end
    end

    data
  end

  def self.word_to_date(str)
    return Time.zone.now.beginning_of_day.days_ago(str.to_i) if str =~ /\A[0-9]{1,3}\z/

    if str =~ /\A([12][0-9]{3})(-([0-1]?[0-9]))?(-([0-3]?[0-9]))?\z/
      year = $1.to_i
      month = $2 ? $3.to_i : 1
      day = $4 ? $5.to_i : 1

      return if day == 0 || month == 0 || day > 31 || month > 12

      return(
        begin
          Time.zone.parse("#{year}-#{month}-#{day}")
        rescue ArgumentError
        end
      )
    end

    return Time.zone.now.beginning_of_day.yesterday if str.downcase == "yesterday"

    titlecase = str.downcase.titlecase

    if Date::DAYNAMES.include?(titlecase)
      return Time.zone.now.beginning_of_week(str.downcase.to_sym)
    end

    if idx = Date::MONTHNAMES.find_index(titlecase) || Date::ABBR_MONTHNAMES.find_index(titlecase)
      delta = Time.zone.now.month - idx
      delta += 12 if delta < 0
      Time.zone.now.beginning_of_month.months_ago(delta)
    end
  end

  def self.min_post_id_no_cache
    return 0 unless SiteSetting.search_prefer_recent_posts?

    offset, has_more =
      Post
        .unscoped
        .order("id desc")
        .offset(SiteSetting.search_recent_posts_size - 1)
        .limit(2)
        .pluck(:id)

    has_more ? offset : 0
  end

  def self.min_post_id(opts = nil)
    return 0 unless SiteSetting.search_prefer_recent_posts?

    # It can be quite slow to count all the posts so let's cache it
    Discourse
      .cache
      .fetch("search-min-post-id:#{SiteSetting.search_recent_posts_size}", expires_in: 1.week) do
        min_post_id_no_cache
      end
  end

  DIGITS_ONLY_REGEXP = /\A\d+\z/
  NON_URI_CHARACTER_REGEXP = /[^\x00-\x7F]|\A[^?]*[^!-~]/
  URL_TOKEN_REGEXP = %r{(?<=\A|\s)"?https?://\S+}
  private_constant :DIGITS_ONLY_REGEXP, :NON_URI_CHARACTER_REGEXP, :URL_TOKEN_REGEXP

  def self.need_segmenting?(data)
    return false if DIGITS_ONLY_REGEXP.match?(data)
    return true if NON_URI_CHARACTER_REGEXP.match?(data)
    !URI.parse(data).path.to_s.start_with?("/")
  rescue URI::InvalidURIError
    true
  end

  attr_accessor :term
  attr_reader :clean_term, :guardian

  def initialize(term, opts = nil)
    @opts = opts || {}
    @guardian = @opts[:guardian] || Guardian.new
    @search_context = @opts[:search_context]
    @blurb_length = @opts[:blurb_length]
    @valid = true
    @page = @opts[:page]
    @search_all_pms = false
    @matched_advanced_filter_names = []

    term = Search.clean_term(term)

    @clean_term = term
    @in_title = false

    term = process_advanced_search!(term)
    if !@order &&
         SiteSetting.search_default_sort_order !=
           SearchSortOrderSiteSetting.value_from_id(:relevance)
      @order = SearchSortOrderSiteSetting.id_from_value(SiteSetting.search_default_sort_order)
    end

    if term.present?
      @term = Search.prepare_data(term, Topic === @search_context ? :topic : nil)
      @original_term = Search.escape_string(@term)
    end

    if @search_pms || @search_all_pms || @opts[:type_filter] == "private_messages"
      @opts[:type_filter] = "private_messages"
      @search_context ||= @guardian.user

      unless @search_context.present? && @guardian.can_see_private_messages?(@search_context.id)
        raise Discourse::InvalidAccess.new
      end
    end

    @opts[:type_filter] = "all_topics" if @search_all_topics && @guardian.user

    @results =
      GroupedSearchResults.new(
        type_filter: @opts[:type_filter],
        term: clean_term,
        blurb_term: term,
        search_context: @search_context,
        blurb_length: @blurb_length,
        is_header_search: !use_full_page_limit,
        can_lazy_load_categories: @guardian.can_lazy_load_categories?,
      )
  end

  def limit
    if use_full_page_limit
      Search.per_filter + 1
    else
      Search.per_facet + 1
    end
  end

  def offset
    if @page && @opts[:type_filter].present?
      (@page - 1) * Search.per_filter
    else
      0
    end
  end

  def valid?
    @valid
  end

  def use_full_page_limit
    @opts[:search_type] == :full_page || Topic === @search_context
  end

  def self.execute(term, opts = nil)
    new(term, opts).execute
  end

  # Query a term
  def execute(readonly_mode: Discourse.readonly_mode?)
    if log_query?(readonly_mode)
      status, search_log_id =
        SearchLog.log(
          term: @clean_term,
          search_type: @opts[:search_type],
          ip_address: @opts[:ip_address],
          user_agent: @opts[:user_agent],
          user_id: @opts[:user_id],
          session_id: @opts[:session_id],
        )
      @results.search_log_id = search_log_id unless status == :error
    end

    is_topic_search = @search_context.present? && @search_context.is_a?(Topic)

    if !@opts[:search_for_id] && !is_topic_search
      @term = filter_short_terms(@term)

      if @term.blank? && @filters.blank? && @order.blank?
        @valid = false
        return
      end
    end

    # If the term is a number or url to a topic, just include that topic
    if @opts[:search_for_id] && %w[topic private_messages all_topics].include?(@results.type_filter)
      if @term =~ /\A\d+\z/
        single_topic(@term.to_i)
      else
        if route = Discourse.route_for(@term)
          if route[:controller] == "topics" && route[:action] == "show"
            topic_id = (route[:id] || route[:topic_id]).to_i
            single_topic(topic_id) if topic_id > 0
          end
        end
      end
    end

    find_grouped_results if @results.posts.blank? && validate_grouped_search_term!

    if preloaded_topic_custom_fields.present? && @results.posts.present?
      topics = @results.posts.map(&:topic)
      Topic.preload_custom_fields(topics, preloaded_topic_custom_fields)
    end

    Search.preload(@results, self)

    trigger_user_search_event(readonly_mode)

    @results
  end

  def self.advanced_order(trigger, enabled: -> { true }, &block)
    advanced_orders[trigger] = { block:, enabled: }
  end

  def self.advanced_orders
    @advanced_orders ||= {}
  end

  def self.advanced_filter(trigger, name: nil, enabled: -> { true }, &block)
    case_insensitive_matcher = Regexp.new(trigger.source, trigger.options | Regexp::IGNORECASE)
    advanced_filters[trigger] = { block:, name:, enabled:, case_insensitive_matcher: }
  end

  def self.advanced_filters
    @advanced_filters ||= {}
  end

  def self.custom_topic_eager_load(tables = nil, enabled: -> { true }, &block)
    (@custom_topic_eager_loads ||= []) << { tables:, block:, enabled: }
  end

  def self.custom_topic_eager_loads
    Array.wrap(@custom_topic_eager_loads)
  end

  advanced_filter(/\Ain:personal-direct\z/i) do |posts|
    if @guardian.user
      posts.joins("LEFT JOIN topic_allowed_groups tg ON posts.topic_id = tg.topic_id").where(
        <<~SQL,
          tg.id IS NULL
          AND posts.topic_id IN (
            SELECT tau.topic_id
            FROM topic_allowed_users tau
            JOIN topic_allowed_users tau2
            ON tau2.topic_id = tau.topic_id
            AND tau2.id != tau.id
            WHERE tau.user_id = :user_id
            GROUP BY tau.topic_id
            HAVING COUNT(*) = 1
          )
        SQL
        user_id: @guardian.user.id,
      )
    end
  end

  advanced_filter(/\Ain:all-pms\z/i) { |posts| posts.private_posts if @guardian.is_admin? }

  advanced_filter(/\Ain:tagged\z/i) { |posts| posts.where(visible_topic_tags.arel.exists) }

  advanced_filter(/\Ain:bots?\z/i) { |posts| posts.where("posts.user_id < 0") }
  advanced_filter(/\Ain:humans?\z/i) { |posts| posts.where("posts.user_id >= 0") }

  advanced_filter(/\Ain:whispers?\z/i) do |posts|
    if @guardian.can_see_whispers?
      posts.where(post_type: Post.types[:whisper])
    else
      posts.where("1 = 0")
    end
  end

  advanced_filter(/\Ain:regular\z/i) { |posts| posts.where(post_type: Post.types[:regular]) }

  advanced_filter(/\Ain:untagged\z/i) { |posts| posts.where.not(visible_topic_tags.arel.exists) }

  advanced_filter(/\Astatus:open\z/i) do |posts|
    posts.where("NOT topics.closed AND NOT topics.archived")
  end

  advanced_filter(/\Astatus:closed\z/i) { |posts| posts.where("topics.closed") }

  advanced_filter(/\Astatus:public\z/i) do |posts|
    category_ids = Category.where(read_restricted: false).pluck(:id)

    posts.where("topics.category_id in (?)", category_ids)
  end

  advanced_filter(/\Astatus:archived\z/i) { |posts| posts.where("topics.archived") }

  advanced_filter(/\Astatus:noreplies\z/i) { |posts| posts.where("topics.posts_count = 1") }

  advanced_filter(/\Astatus:single_user\z/i) { |posts| posts.where("topics.participant_count = 1") }

  advanced_filter(/\Aposts_count:(\d+)\z/i) do |posts, match|
    posts.where("topics.posts_count = ?", match.to_i)
  end

  advanced_filter(/\Amin_post_count:(\d+)\z/i) do |posts, match|
    posts.where("topics.posts_count >= ?", match.to_i)
  end

  advanced_filter(/\Amin_posts:(\d+)\z/i) do |posts, match|
    posts.where("topics.posts_count >= ?", match.to_i)
  end

  advanced_filter(/\Amax_posts:(\d+)\z/i) do |posts, match|
    posts.where("topics.posts_count <= ?", match.to_i)
  end

  advanced_filter(/\Ain:first|^f\z/i) { |posts| posts.where("posts.post_number = 1") }

  advanced_filter(/\Ain:replies\z/i) { |posts| posts.where("posts.post_number > 1") }

  advanced_filter(/\Ain:pinned\z/i) { |posts| posts.where.not(topics: { pinned_at: nil }) }

  advanced_filter(/\Ain:wiki\z/i) { |posts, match| posts.where(wiki: true) }

  advanced_filter(/\Abadge:(.*)\z/i) do |posts, match|
    badge_id = Badge.where("name ilike ? OR id = ?", match, match.to_i).pick(:id)
    if badge_id
      posts.where(
        "posts.user_id IN (SELECT ub.user_id FROM user_badges ub WHERE ub.badge_id = ?)",
        badge_id,
      )
    else
      posts.where("1 = 0")
    end
  end

  def post_action_type_filter(posts, post_action_type)
    posts.where(
      "posts.id IN (
      SELECT pa.post_id FROM post_actions pa
      WHERE pa.user_id = ? AND
            pa.post_action_type_id = ? AND
            deleted_at IS NULL
    )",
      @guardian.user.id,
      post_action_type,
    )
  end

  advanced_filter(/\Ain:(likes)\z/i) do |posts, match|
    post_action_type_filter(posts, PostActionType.types[:like]) if @guardian.user
  end

  # NOTE: With polymorphic bookmarks it may make sense to possibly expand
  # this at some point, as it only acts on posts at the moment. On the other
  # hand, this may not be necessary, as the user bookmark list has advanced
  # search based on a RegisteredBookmarkable's #search_query method.
  advanced_filter(/\Ain:(bookmarks)\z/i) do |posts, match|
    posts.where(<<~SQL, @guardian.user.id) if @guardian.user
        posts.id IN (
          SELECT bookmarkable_id FROM bookmarks
          WHERE bookmarks.user_id = ? AND bookmarks.bookmarkable_type = 'Post'
        )
      SQL
  end

  advanced_filter(/\Ain:posted\z/i) do |posts|
    posts.where("posts.user_id = ?", @guardian.user.id) if @guardian.user
  end

  advanced_filter(/\Ain:(created|mine)\z/i) do |posts|
    posts.where(user_id: @guardian.user.id, post_number: 1) if @guardian.user
  end

  advanced_filter(/\Acreated:@(.*)\z/i) do |posts, match|
    user_id = User.where(username_lower: match.downcase).pick(:id)
    posts.where(user_id: user_id, post_number: 1)
  end

  advanced_filter(/\Ain:(watching|tracking)\z/i) do |posts, match|
    if @guardian.user
      level = TopicUser.notification_levels[match.downcase.to_sym]
      posts.where(
        "posts.topic_id IN (
                    SELECT tu.topic_id FROM topic_users tu
                    WHERE tu.user_id = :user_id AND
                          tu.notification_level >= :level
                   )",
        user_id: @guardian.user.id,
        level: level,
      )
    end
  end

  advanced_filter(/\Ain:seen\z/i) do |posts|
    if @guardian.user
      posts.joins(
        "INNER JOIN post_timings ON
          post_timings.topic_id = posts.topic_id
          AND post_timings.post_number = posts.post_number
          AND post_timings.user_id = #{ActiveRecord::Base.connection.quote(@guardian.user.id)}
        ",
      )
    end
  end

  advanced_filter(/\Ain:unseen\z/i) do |posts|
    if @guardian.user
      posts.joins(
        "LEFT JOIN post_timings ON
          post_timings.topic_id = posts.topic_id
          AND post_timings.post_number = posts.post_number
          AND post_timings.user_id = #{ActiveRecord::Base.connection.quote(@guardian.user.id)}
        ",
      ).where("post_timings.user_id IS NULL")
    end
  end

  advanced_filter(/\Awith:images\z/i) { |posts| posts.where.not(posts: { image_upload_id: nil }) }

  advanced_filter(/\Acategor(?:y|ies):(.+)\z/i) do |posts, terms|
    category_ids = []

    matches =
      terms
        .split(",")
        .map do |term|
          if term[0] == "="
            [term[1..-1], true]
          else
            [term, false]
          end
        end
        .to_h

    if matches.present?
      sql = <<~SQL
      SELECT c.id, term
      FROM
          categories c
      JOIN
          unnest(ARRAY[:matches]) AS term ON
          #{Category.normalize_sql("c.slug")} ILIKE #{Category.normalize_sql("term")} OR
          #{Category.normalize_sql("c.name")} ILIKE #{Category.normalize_sql("term")} OR
          (term ~ '^[0-9]{1,10}$' AND c.id = term::int)
      SQL

      found = DB.query(sql, matches: matches.keys)

      if found.present?
        found.each do |row|
          category_ids << row.id
          @category_filter_matched ||= true
          category_ids += Category.subcategory_ids(row.id) if !matches[row.term]
        end
      end
    end

    if category_ids.present?
      posts.where("topics.category_id IN (?)", category_ids.uniq)
    else
      posts.where("1 = 0")
    end
  end

  advanced_filter(/\A\#([\p{L}\p{M}0-9\-:=]+)\z/i) do |posts, match|
    category_slug, subcategory_slug = match.to_s.split(":")
    next unless category_slug

    exact = true
    if category_slug[0] == "="
      category_slug = category_slug[1..-1]
    else
      exact = false
    end

    category_id =
      if subcategory_slug
        Category
          .where(
            "#{Category.normalize_sql("slug")} = #{Category.normalize_sql("?")}",
            subcategory_slug,
          )
          .where(
            parent_category_id:
              Category.where(
                "#{Category.normalize_sql("slug")} = #{Category.normalize_sql("?")}",
                category_slug,
              ).select(:id),
          )
          .pick(:id)
      else
        Category
          .where(
            "#{Category.normalize_sql("slug")} = #{Category.normalize_sql("?")}",
            category_slug,
          )
          .order("case when parent_category_id is null then 0 else 1 end")
          .pick(:id)
      end

    if category_id
      category_ids = [category_id]
      category_ids += Category.subcategory_ids(category_id) if !exact

      @category_filter_matched ||= true
      posts.where("topics.category_id IN (?)", category_ids)
    else
      # try a possible tag match
      tag_id = DiscourseTagging.visible_tag_ids_resolving_synonyms([category_slug], @guardian).first
      if tag_id
        posts.where(<<~SQL, tag_id)
          topics.id IN (
            SELECT DISTINCT(tt.topic_id)
            FROM topic_tags tt
            WHERE tt.tag_id = ?
          )
        SQL
      else
        if tag_group_id = TagGroup.visible(@guardian).find_id_by_slug(category_slug)
          posts.where(<<~SQL, tag_group_id)
            topics.id IN (
              SELECT DISTINCT(tt.topic_id)
              FROM topic_tags tt
              WHERE tt.tag_id in (
                SELECT tag_id
                FROM tag_group_memberships
                WHERE tag_group_id = ?
              )
              AND tt.tag_id IN (#{visible_tags.select(:id).to_sql})
            )
          SQL

          # a bit yucky but we got to add the term back in
        elsif match.to_s.length >= min_search_term_length
          posts.where <<~SQL
            posts.id IN (
              SELECT post_id FROM post_search_data pd1
              WHERE pd1.search_data @@ #{Search.ts_query(term: "##{match}")})
          SQL
        end
      end
    end
  end

  advanced_filter(/\Agroup:(.+)\z/i) do |posts, match|
    group_query =
      Group
        .visible_groups(@guardian.user)
        .members_visible_groups(@guardian.user)
        .where("groups.name ILIKE ? OR (groups.id = ? AND groups.id > 0)", match, match.to_i)

    DiscoursePluginRegistry.search_groups_set_query_callbacks.each do |cb|
      group_query = cb.call(group_query, @term, @guardian)
    end

    group_id = group_query.pick(:id)

    if group_id
      posts.where(
        "posts.user_id IN (select gu.user_id from group_users gu where gu.group_id = ?)",
        group_id,
      )
    else
      posts.where("1 = 0")
    end
  end

  advanced_filter(/\Agroup_messages:(.+)\z/i) do |posts, match|
    group_id =
      Group
        .visible_groups(@guardian.user)
        .members_visible_groups(@guardian.user)
        .where(has_messages: true)
        .where("name ilike ? OR (id = ? AND id > 0)", match, match.to_i)
        .pick(:id)

    if group_id
      posts.where(
        "posts.topic_id IN (SELECT topic_id FROM topic_allowed_groups WHERE group_id = ?)",
        group_id,
      )
    else
      posts.where("1 = 0")
    end
  end

  advanced_filter(/\Auser:(.+)\z/i) do |posts, match|
    user_id =
      User
        .where(staged: false)
        .where("username_lower = ? OR id = ?", match.downcase, match.to_i)
        .pick(:id)
    if user_id
      posts.where("posts.user_id = ?", user_id)
    else
      posts.where("1 = 0")
    end
  end

  advanced_filter(/\A\@(\S+)\z/i) do |posts, match|
    username = User.normalize_username(match)

    user_id = User.not_staged.where(username_lower: username).pick(:id)

    user_id = @guardian.user&.id if !user_id && username == "me"

    if user_id
      posts.where("posts.user_id = ?", user_id)
    else
      posts.where("1 = 0")
    end
  end

  BEFORE_ADVANCED_FILTER_NAME = "before"

  advanced_filter(/\Abefore:(.*)\z/i, name: BEFORE_ADVANCED_FILTER_NAME) do |posts, match|
    if date = Search.word_to_date(match)
      posts.where("posts.created_at < ?", date)
    else
      posts.none
    end
  end

  AFTER_ADVANCED_FILTER_NAME = "after"

  advanced_filter(/\Aafter:(.*)\z/i, name: AFTER_ADVANCED_FILTER_NAME) do |posts, match|
    if date = Search.word_to_date(match)
      posts.where("posts.created_at > ?", date)
    else
      posts.none
    end
  end

  advanced_filter(/\Atags?:([\p{L}\p{M}0-9,\-_+]+)\z/i) do |posts, match|
    search_tags(posts, match, positive: true)
  end

  advanced_filter(/\A\-tags?:([\p{L}\p{M}0-9,\-_+]+)\z/i) do |posts, match|
    search_tags(posts, match, positive: false)
  end

  advanced_filter(/\Afiletypes?:([a-zA-Z0-9,\-_]+)\z/i) do |posts, match|
    file_extensions = match.split(",").map(&:downcase)
    posts.where(
      "posts.id IN (
      SELECT post_id
        FROM topic_links
       WHERE extension IN (:file_extensions)

      UNION

      SELECT upload_references.target_id
        FROM uploads
        JOIN upload_references ON upload_references.target_type = 'Post' AND upload_references.upload_id = uploads.id
       WHERE lower(uploads.extension) IN (:file_extensions)
    )",
      file_extensions: file_extensions,
    )
  end

  advanced_filter(/\Amin_views:(\d+)\z/i) do |posts, match|
    posts.where("topics.views >= ?", match.to_i)
  end

  advanced_filter(/\Amax_views:(\d+)\z/i) do |posts, match|
    posts.where("topics.views <= ?", match.to_i)
  end

  advanced_filter(/\Alocale:([a-zA-Z0-9_-]+)\z/i) do |posts, match|
    case match.downcase
    when "none", "null"
      posts.where("posts.locale IS NULL")
    when "any", "present"
      posts.where("posts.locale IS NOT NULL")
    else
      locale = match.downcase.gsub("-", "_")
      base_locale = locale.split("_").first
      posts.where("posts.locale LIKE ?", "#{base_locale}%")
    end
  end

  def apply_filters(posts)
    @filters.each do |block, match|
      if block.arity == 1
        posts = instance_exec(posts, &block) || posts
      else
        posts = instance_exec(posts, match, &block) || posts
      end
    end if @filters
    posts
  end

  def apply_order(
    posts,
    aggregate_search: false,
    allow_relevance_search: true,
    type_filter: "all_topics"
  )
    if @order == :latest
      if @in_title
        posts = posts.order("topics.bumped_at DESC")
      elsif aggregate_search
        posts = posts.order("MAX(posts.created_at) DESC")
      else
        posts = posts.reorder("posts.created_at DESC")
      end
    elsif @order == :oldest
      if @in_title
        posts = posts.order("topics.bumped_at ASC")
      elsif aggregate_search
        posts = posts.order("MAX(posts.created_at) ASC")
      else
        posts = posts.reorder("posts.created_at ASC")
      end
    elsif @order == :latest_topic
      if aggregate_search
        posts = posts.order("MAX(topics.created_at) DESC")
      else
        posts = posts.order("topics.created_at DESC")
      end
    elsif @order == :oldest_topic
      if aggregate_search
        posts = posts.order("MAX(topics.created_at) ASC")
      else
        posts = posts.order("topics.created_at ASC")
      end
    elsif @order == :views
      if aggregate_search
        posts = posts.order("MAX(topics.views) DESC")
      else
        posts = posts.order("topics.views DESC")
      end
    elsif @order == :likes
      if aggregate_search
        posts = posts.order("MAX(posts.like_count) DESC")
      else
        posts = posts.order("posts.like_count DESC")
      end
    elsif @order == :read && @guardian.user
      posts =
        posts
          .joins(
            "JOIN topic_users tu ON tu.topic_id = posts.topic_id AND tu.user_id = #{@guardian.user.id.to_i}",
          )
          .where.not(tu: { last_visited_at: nil })

      if aggregate_search
        posts = posts.order("MAX(tu.last_visited_at) DESC")
      else
        posts = posts.reorder("tu.last_visited_at DESC")
      end
    elsif allow_relevance_search
      posts = sort_by_relevance(posts, type_filter: type_filter, aggregate_search: aggregate_search)
    end

    if @order
      advanced_order = Search.advanced_orders[@order]
      posts = advanced_order[:block].call(posts) if advanced_order.try(:[], :enabled).try(:call)
    end

    posts
  end

  private

  def search_tags(posts, match, positive:)
    return if match.nil?
    match.downcase!
    modifier = positive ? "" : "NOT"

    if match.include?("+")
      tag_groups = resolve_all_tag_groups(match.split("+"))
      return positive ? posts.none : posts if tag_groups.nil?

      matched_tag_ids = []
      matched_group_indices = []
      tag_groups.each_with_index do |group_ids, group_index|
        group_ids.each do |tag_id|
          matched_tag_ids << tag_id
          matched_group_indices << group_index
        end
      end

      posts.where(
        "topics.id #{modifier} IN (
        SELECT tt.topic_id
        FROM topic_tags tt
        JOIN unnest(ARRAY[?]::int[], ARRAY[?]::int[]) AS matched(tag_id, group_index)
          ON matched.tag_id = tt.tag_id
        GROUP BY tt.topic_id
        HAVING COUNT(DISTINCT matched.group_index) = ?
      )",
        matched_tag_ids,
        matched_group_indices,
        tag_groups.length,
      )
    else
      tag_ids = DiscourseTagging.visible_tag_ids_resolving_synonyms(match.split(","), @guardian)
      return positive ? posts.none : posts if tag_ids.empty?

      posts.where(
        "#{modifier} EXISTS (
        SELECT 1 FROM topic_tags tt
        WHERE tt.topic_id = topics.id AND tt.tag_id IN (?)
      )",
        tag_ids,
      )
    end
  end

  def visible_topic_tags
    DiscourseTagging.visible_topic_tags(@guardian).where("topic_tags.topic_id = posts.topic_id")
  end

  def visible_tags
    @visible_tags ||= DiscourseTagging.visible_tags(@guardian)
  end

  def resolve_tag_synonyms(tag_names)
    synonym_map =
      visible_tags
        .where_name(tag_names)
        .where.not(target_tag_id: nil)
        .includes(:target_tag)
        .to_h { |synonym| [synonym.name.downcase, synonym.target_tag.name.downcase] }

    return tag_names if synonym_map.empty?

    tag_names.map { |name| synonym_map[name] || name }
  end

  def resolve_all_tag_groups(raw_names)
    requested_names = raw_names.reject(&:blank?).uniq
    return if requested_names.empty?

    name_sql = Search.wrap_unaccent("lower(tags.name)")
    normalized_names =
      if SiteSetting.search_ignore_accents
        DB.query_single(
          "SELECT unaccent(lower(name)) FROM unnest(ARRAY[:names]::text[]) AS name",
          names: requested_names,
        ).uniq
      else
        requested_names
      end

    rows =
      visible_tags.where("#{name_sql} IN (?)", normalized_names).pluck(
        :id,
        Arel.sql(name_sql),
        :target_tag_id,
      )
    return if rows.empty?

    has_synonyms = rows.any? { |_, _, target_tag_id| target_tag_id.present? }
    allowed_ids =
      if has_synonyms
        canonical_ids = rows.map { |id, _, target_tag_id| target_tag_id || id }.uniq
        visible_tags.where(id: canonical_ids).pluck(:id).to_set
      else
        rows.map(&:first).to_set
      end

    ids_by_name = Hash.new { |hash, key| hash[key] = [] }
    rows.each do |id, normalized_name, target_tag_id|
      canonical_id = target_tag_id || id
      ids_by_name[normalized_name] << canonical_id if allowed_ids.include?(canonical_id)
    end

    groups = normalized_names.map { |name| ids_by_name[name].uniq.sort }
    return nil if groups.any?(&:empty?)

    groups.uniq
  end

  def process_advanced_search!(term)
    term
      .to_s
      .scan(/(([^" \t\n\x0B\f\r]+)?(("[^"]+")?))/)
      .to_a
      .map do |(word, _)|
        next if word.blank?

        found = false

        cleaned = word.gsub(/["']/, "")

        Search.advanced_filters.each_value do |options|
          block = options[:block]
          name = options[:name]
          next unless options[:enabled].call

          if cleaned =~ options[:case_insensitive_matcher]
            (@filters ||= []) << [block, $1]
            @matched_advanced_filter_names << name if name
            found = true
          end
        end

        if word == "l"
          @order = :latest
          nil
        elsif word == "r"
          @order = :read if @guardian.user
          nil
        elsif word =~ /\Aorder:\w+\z/i
          @order = word.downcase.gsub("order:", "").to_sym
          nil
        elsif word =~ /\Ain:title\z/i || word == "t"
          @in_title = true
          nil
        elsif word =~ /\Atopic:(\d+)\z/i
          topic_id = $1.to_i
          if topic_id > 0
            topic = Topic.find_by(id: topic_id)
            @search_context = topic if @guardian.can_see?(topic)
          end
          nil
        elsif word =~ /\Ain:all\z/i
          @search_all_topics = true
          nil
        elsif word =~ /\Ain:all-posts\z/i
          @all_posts = true
          nil
        elsif word =~ /\Ain:personal\z/i
          @search_pms = true
          nil
        elsif word =~ /\Ain:messages\z/i
          @search_pms = true
          nil
        elsif word =~ /\Ain:personal-direct\z/i
          @search_pms = true
          nil
        elsif word =~ /\Ain:all-pms\z/i
          @search_all_pms = true
          nil
        elsif word =~ /\Agroup_messages:(.+)\z/i
          @search_pms = true
          nil
        elsif word =~ /\Apersonal_messages:(.+)\z/i
          if user = User.find_by_username($1)
            @search_pms = true
            @search_context = user
          end

          nil
        elsif word =~ /\Ainclude:(invisible|unlisted)\z/i
          @include_invisible = true if @guardian.can_see_unlisted_topics?
          nil
        else
          found ? nil : word
        end
      end
      .compact
      .join(" ")
  end

  def find_grouped_results
    Topic::KeywordSearch.with_statement_timeout do
      if @results.type_filter.present?
        if Search.facets.exclude?(@results.type_filter)
          raise Discourse::InvalidAccess.new("invalid type filter")
        end
        # calling protected methods
        send("#{@results.type_filter}_search")
      else
        if @term.present? && !@search_context
          user_search
          category_search
          tags_search
          groups_search
        end
        topic_search
      end
    end

    @results
  rescue ActiveRecord::StatementInvalid
    # In the event of a PG:Error return nothing, it is likely they used a foreign language whose
    # locale is not supported by postgres
  end

  # If we're searching for a single topic
  def single_topic(id)
    if @opts[:restrict_to_archetype].present?
      archetype =
        (
          if @opts[:restrict_to_archetype] == Archetype.default
            Archetype.default
          else
            Archetype.private_message
          end
        )

      post =
        posts_scope.joins(:topic).find_by(
          "topics.id = :id AND topics.archetype = :archetype AND posts.post_number = 1",
          id: id,
          archetype: archetype,
        )
    else
      post = posts_scope.find_by(topic_id: id, post_number: 1)
    end

    return nil unless @guardian.can_see?(post)
    return nil if @opts[:exclude_private_messages] && post.topic.private_message?

    @results.add(post)
    @results
  end

  def secure_category_ids
    return @secure_category_ids unless @secure_category_ids.nil?
    @secure_category_ids = @guardian.secure_category_ids
  end

  def category_search
    # scope is leaking onto Category, this is not good and probably a bug in Rails
    # the secure_category_ids will invoke the same method on User, it calls Category.where
    # however the scope from the query below is leaking in to Category, this works around
    # the issue while we figure out what is up in Rails
    secure_category_ids

    categories =
      Category.includes(:category_search_data).references(:category_search_data).secured(@guardian)
    matching_categories = categories.where("category_search_data.search_data @@ #{ts_query}")

    if SiteSetting.content_localization_enabled
      localizations = CategoryLocalization.matching_locale(I18n.locale)
      if SiteSetting.content_localization_use_default_locale_when_unsupported
        localizations =
          localizations.or(CategoryLocalization.matching_locale(SiteSetting.default_locale))
      end
      localized_category_ids =
        localizations.where(
          "to_tsvector(#{default_ts_config}, #{Search.wrap_unaccent("category_localizations.name")}) @@ #{ts_query}",
        ).select(:category_id)
      matching_categories = matching_categories.or(categories.where(id: localized_category_ids))
    end

    matching_categories
      .order("topics_month DESC")
      .limit(limit)
      .each { |category| @results.add(category) }
  end

  def can_search_users?
    !(SiteSetting.hide_user_profiles_from_public && !@guardian.user)
  end

  def user_search
    return unless can_search_users?

    # Exclude B weight from search which is the weight `User#name` is indexed with in `SearchIndexer.update_users_index`
    query = ts_query("simple", weight_filter: SiteSetting.enable_names ? nil : "AC")

    users =
      User
        .includes(:user_search_data)
        .references(:user_search_data)
        .where(active: true)
        .where(staged: false)
        .where("user_search_data.search_data @@ #{query}")
        .order("CASE WHEN username_lower = '#{@original_term.downcase}' THEN 0 ELSE 1 END")
        .order(
          Arel.sql(
            "CASE WHEN #{@guardian.can_see_profile_sql} THEN users.last_posted_at END DESC NULLS LAST, users.id ASC",
          ),
        )
        .limit(limit)

    if !SiteSetting.enable_listing_suspended_users_on_search && !@guardian.user&.admin
      users = users.where(suspended_at: nil)
    end

    users = DiscoursePluginRegistry.apply_modifier(:search_user_search, users)

    users_custom_data_query =
      DB.query(<<~SQL, user_ids: users.pluck(:id), term: "%#{@original_term.downcase}%")
      SELECT user_custom_fields.user_id, user_fields.name, user_custom_fields.value FROM user_custom_fields
      INNER JOIN user_fields ON user_fields.id = REPLACE(user_custom_fields.name, 'user_field_', '')::INTEGER AND user_fields.searchable IS TRUE
      WHERE user_id IN (:user_ids)
      AND user_custom_fields.name LIKE 'user_field_%'
      AND user_custom_fields.value ILIKE :term
    SQL
    users_custom_data =
      users_custom_data_query.reduce({}) do |acc, row|
        acc[row.user_id] = Array.wrap(acc[row.user_id]) << { name: row.name, value: row.value }
        acc
      end

    users.each do |user|
      user.custom_data = users_custom_data[user.id] || []
      @results.add(user)
    end
  end

  def groups_search
    group_query =
      Group.visible_groups(@guardian.user, "groups.name ASC", include_everyone: false).where(
        "groups.name ILIKE :term OR groups.full_name ILIKE :term",
        term: "%#{@term}%",
      )

    DiscoursePluginRegistry.search_groups_set_query_callbacks.each do |cb|
      group_query = cb.call(group_query, @term, @guardian)
    end

    groups = group_query.limit(limit)

    groups.each { |group| @results.add(group) }
  end

  def tags_search
    return unless SiteSetting.tagging_enabled

    tags = Tag.browsable(@guardian).includes(:tag_search_data).references(:tag_search_data)
    matching_tags = tags.where("tag_search_data.search_data @@ #{ts_query}")

    if SiteSetting.content_localization_enabled
      localizations = TagLocalization.matching_locale(I18n.locale)
      if SiteSetting.content_localization_use_default_locale_when_unsupported
        localizations =
          localizations.or(TagLocalization.matching_locale(SiteSetting.default_locale))
      end
      localized_tag_ids =
        localizations.where(
          "to_tsvector(#{default_ts_config}, #{Search.wrap_unaccent("tag_localizations.name")}) @@ #{ts_query}",
        ).select(:tag_id)
      matching_tags = matching_tags.or(tags.where(id: localized_tag_ids))
    end

    matching_tags.order("name asc").limit(limit).each { |tag| @results.add(tag) }
  end

  def exclude_topics_search
    if @term.present?
      user_search
      category_search
      tags_search
      groups_search
    end
  end

  DEFAULT_CATEGORY_SEARCH_PRIORITY = 2
  LATEST_CANDIDATE_POSTS = 10_000

  PHRASE_MATCH_REGEXP_PATTERN = '"([^"]+)"'

  def posts_query(limit, type_filter: nil, aggregate_search: false)
    posts =
      Post.where(post_type: Topic.visible_post_types(@guardian.user), hidden: false).joins(
        :post_search_data,
        :topic,
      )

    if type_filter != "private_messages"
      posts = posts.joins("LEFT JOIN categories ON categories.id = topics.category_id")
    end

    is_topic_search = @search_context.present? && @search_context.is_a?(Topic)
    posts = posts.where("topics.visible") unless is_topic_search || @include_invisible

    if type_filter == "private_messages" || (is_topic_search && @search_context.private_message?)
      posts =
        posts.where(
          "topics.archetype = ? AND post_search_data.private_message",
          Archetype.private_message,
        )

      posts = posts.private_posts_for_user(@guardian.user) unless @guardian.is_admin?
    elsif type_filter == "all_topics"
      private_posts =
        posts.where(
          "topics.archetype = ? AND post_search_data.private_message",
          Archetype.private_message,
        ).private_posts_for_user(@guardian.user)

      posts =
        posts.where(
          "topics.archetype <> ? AND NOT post_search_data.private_message",
          Archetype.private_message,
        ).or(private_posts)
    else
      posts =
        posts.where(
          "topics.archetype <> ? AND NOT post_search_data.private_message",
          Archetype.private_message,
        )
    end

    if @term.present?
      if is_topic_search
        term_without_quote = @term
        term_without_quote = $1 if @term =~ /"(.+)"/
        term_without_quote = $1 if @term =~ /'(.+)'/

        posts = posts.joins("JOIN users u ON u.id = posts.user_id")
        user_search_fields = +"posts.raw || ' ' || post_search_data.raw_data || ' ' || u.username"
        user_search_fields << " || ' ' || COALESCE(u.name, '')" if SiteSetting.enable_names
        posts = posts.where("#{user_search_fields} ILIKE ?", "%#{term_without_quote}%")
      else
        posts = posts.where(post_number: 1) if @in_title
        weight_filter = weights == "ABCD" ? nil : weights
        posts = posts.where("post_search_data.search_data @@ #{ts_query(weight_filter:)}")
        exact_terms = @term.scan(Regexp.new(PHRASE_MATCH_REGEXP_PATTERN)).flatten

        exact_terms.each do |exact|
          posts =
            posts.where("posts.raw ILIKE :exact OR topics.title ILIKE :exact", exact: "%#{exact}%")
        end
      end
    end

    posts = apply_filters(posts)
    if @opts[:exclude_private_messages]
      posts = posts.where.not(topics: { archetype: Archetype.private_message })
    end

    # If we have a search context, prioritize those posts first
    posts =
      if @search_context.present?
        if @search_context.is_a?(User)
          if type_filter == "private_messages"
            if @guardian.is_admin? && !@search_all_pms
              posts.private_posts_for_user(@search_context)
            else
              posts
            end
          else
            posts.where("posts.user_id = #{@search_context.id}")
          end
        elsif @search_context.is_a?(Category)
          category_ids =
            Category
              .where(parent_category_id: @search_context.id)
              .pluck(:id)
              .push(@search_context.id)

          posts.where("topics.category_id IN (?)", category_ids)
        elsif is_topic_search
          posts = posts.where("topics.id = ?", @search_context.id)
          posts = posts.order("posts.post_number ASC") unless @order
          posts
        elsif @search_context.is_a?(Tag)
          posts = posts.joins("LEFT JOIN topic_tags ON topic_tags.topic_id = topics.id")
          posts = posts.joins("LEFT JOIN tags ON tags.id = topic_tags.tag_id")
          posts.where("tags.id = ?", @search_context.id)
        end
      else
        posts = categories_ignored(posts) unless @category_filter_matched
        posts
      end

    if type_filter != "private_messages"
      posts =
        if secure_category_ids.present?
          posts.where(
            "(topics.category_id IS NULL) OR (NOT categories.read_restricted) OR (categories.id IN (?))",
            secure_category_ids,
          ).references(:categories)
        else
          posts.where(
            "(topics.category_id IS NULL) OR (NOT categories.read_restricted)",
          ).references(:categories)
        end
    end

    allow_relevance_search = !is_topic_search
    posts = apply_order(posts, aggregate_search:, allow_relevance_search:, type_filter:)
    posts = posts.offset(offset)
    posts.limit(limit)
  end

  def weights
    # A is for title
    # B is for category
    # C is for tags
    # D is for cooked
    @in_title ? "A" : (SiteSetting.tagging_enabled ? "ABCD" : "ABD")
  end

  def sort_by_relevance(posts, type_filter:, aggregate_search:)
    if type_filter != "private_messages"
      weights_sql = category_priority_weights

      rankings = [category_search_priority]
      rankings << exact_title_ranking(weights_sql) if title_match_topic_ids.present?
      rankings << (
        if @term.blank?
          "(#{weights_sql})"
        else
          "(#{ts_rank_cd(weight_filter: weights)} * #{weights_sql})"
        end
      )

      rankings.each do |ranking|
        posts = posts.order(aggregate_search ? "MAX(#{ranking}) DESC" : "#{ranking} DESC")
      end
    end

    posts.order("topics.bumped_at DESC")
  end

  def exact_title_ranking(weights_sql = category_priority_weights)
    ranking = "#{ts_rank_cd(weight_filter: "A", prefix_match: false)} * #{weights_sql}"
    return ranking if enough_title_matches?

    "(CASE WHEN topics.id IN (#{title_match_topic_ids.join(", ")}) THEN #{ranking} ELSE 0 END)"
  end

  def enough_title_matches?
    title_match_topic_ids.size >= limit + offset
  end

  def title_match_topic_ids
    @title_match_topic_ids ||=
      if SiteSetting.prioritize_exact_search_title_match && @term.present?
        ActiveRecord::Base.connection.select_values(
          "#{title_match_topics_sql} LIMIT #{limit + offset}",
        )
      else
        []
      end
  end

  def title_match_topics_sql
    <<~SQL
      SELECT topic_search_data.topic_id
      FROM topic_search_data
      WHERE topic_search_data.search_data @@ #{ts_query(weight_filter: "A", prefix_match: false)}
    SQL
  end

  def category_search_priority
    <<~SQL
      (
        CASE categories.search_priority
        WHEN #{Searchable::PRIORITIES[:very_high]}
        THEN 3
        WHEN #{Searchable::PRIORITIES[:very_low]}
        THEN 1
        ELSE #{DEFAULT_CATEGORY_SEARCH_PRIORITY}
        END
      )
    SQL
  end

  def category_priority_weights
    rank_sort_priorities = [["topics.archived", 0.85], ["topics.closed", 0.9]]

    rank_sort_priorities =
      DiscoursePluginRegistry.apply_modifier(
        :search_rank_sort_priorities,
        rank_sort_priorities,
        self,
      )

    <<~SQL
      (
        CASE categories.search_priority
          WHEN #{Searchable::PRIORITIES[:low]}
          THEN #{SiteSetting.category_search_priority_low_weight.to_f}
          WHEN #{Searchable::PRIORITIES[:high]}
          THEN #{SiteSetting.category_search_priority_high_weight.to_f}
          ELSE 1.0
        END
        *
        CASE
          #{rank_sort_priorities.sort_by { |_, pri| -pri }.map { |k, v| "WHEN #{k} THEN #{v}" }.join("\n")}
          ELSE 1.0
        END
      )
    SQL
  end

  def ts_rank_cd(weight_filter:, prefix_match: true)
    <<~SQL
      TS_RANK_CD(
        #{SiteSetting.search_ranking_weights.present? ? "'#{SiteSetting.search_ranking_weights}'," : ""}
        post_search_data.search_data,
        #{@term.blank? ? "" : ts_query(weight_filter: weight_filter, prefix_match: prefix_match)},
        #{SiteSetting.search_ranking_normalization}|32
      )
      SQL
  end

  def validate_grouped_search_term!
    if @results.type_filter.present?
      return true if Search.facets.exclude?(@results.type_filter)
      validate_search_term! if @results.type_filter != "user"
      if can_search_users? &&
           (@results.type_filter == "user" || @results.type_filter == "exclude_topics")
        validate_search_term!(ts_config: "simple")
      end
    else
      validate_search_term!
      validate_search_term!(ts_config: "simple") if !@search_context && can_search_users?
    end

    true
  rescue ActiveRecord::StatementInvalid
    # In the event of a PG:Error return nothing, it is likely they used a foreign language whose
    # locale is not supported by postgres
    false
  end

  def validate_search_term!(ts_config: nil)
    return if @term.blank?

    config_key = ts_config || Search.ts_config
    cache_key = [config_key, @term]
    @validated_ts_configs ||= Set.new
    return if @validated_ts_configs.include?(cache_key)

    ts_query(ts_config)
    @validated_ts_configs << cache_key
  end

  def unaccented_term
    return @term if @term.blank?

    @unaccented_term_cache ||= {}
    @unaccented_term_cache[@term] ||= Search.send(:normalize_tsquery_term!, @term)
  end

  def categories_ignored(posts)
    posts.where(<<~SQL, Searchable::PRIORITIES[:ignore])
    (categories.search_priority IS NULL OR categories.search_priority IS NOT NULL AND categories.search_priority <> ?)
    SQL
  end

  def self.default_ts_config
    "'#{Search.ts_config}'"
  end

  def default_ts_config
    self.class.default_ts_config
  end

  def self.ts_query(
    term:,
    ts_config: nil,
    joiner: nil,
    weight_filter: nil,
    prefix_match: true,
    extra_term: nil,
    extra_weight_filter: nil
  )
    normalized = normalize_tsquery_term!(term)
    build_validated_tsquery(
      normalized,
      ts_config:,
      joiner:,
      weight_filter:,
      prefix_match:,
      extra_term:,
      extra_weight_filter:,
    )
  end

  def self.to_tsquery(ts_config: nil, term:, joiner: nil)
    build_tsquery_sql(unaccent(term).to_s.gsub("?", " "), ts_config:, joiner:)
  end

  def self.set_tsquery_weight_filter(term, weight_filter, prefix_match: true)
    format_weighted_tsquery_term(normalize_tsquery_term!(term), weight_filter, prefix_match:)
  end

  def self.bound_tsquery_term(term)
    term.to_s.gsub("?", " ")[0, MAX_SEARCH_TERM_LENGTH]
  end

  def self.ensure_bounded_tsquery!(term)
    if term.to_s.length > MAX_SEARCH_TERM_LENGTH
      raise Discourse::InvalidParameters.new(I18n.t("search.term_too_long"))
    end

    term
  end

  SIMPLE_RAW_TSQUERY_REGEX = /\A[A-Za-z0-9]+(?:\s*\|\s*[A-Za-z0-9]+)*\z/

  def self.validate_plainto_tsquery!(term)
    return if term.blank?

    ensure_bounded_tsquery!(term)
    upper_bound = max_ascii_tsquery_operands(term)
    return if upper_bound && upper_bound <= MAX_SEARCH_TERM_WORDS

    sql =
      ActiveRecord::Base.sanitize_sql_array(
        ["SELECT NUMNODE(PLAINTO_TSQUERY(:ts_config, :term))", { ts_config:, term: }],
      )
    nodes = ActiveRecord::Base.connection.select_value(sql).to_i
    if (nodes + 1) / 2 > MAX_SEARCH_TERM_WORDS
      raise Discourse::InvalidParameters.new(I18n.t("search.term_too_long"))
    end
  end

  def self.validate_raw_tsquery!(ts_query)
    ensure_bounded_tsquery!(ts_query)
    if ts_query.ascii_only? && SIMPLE_RAW_TSQUERY_REGEX.match?(ts_query) &&
         ts_query.count("|") + 1 <= MAX_SEARCH_TERM_WORDS
      return ts_query
    end

    sql =
      ActiveRecord::Base.sanitize_sql_array(
        [
          "SELECT NUMNODE(q), (SELECT COUNT(*) FROM regexp_matches(q::text, '''([^'']|'''')*''', 'g')) FROM to_tsquery(:ts_config, :ts_query) AS q",
          { ts_config:, ts_query: },
        ],
      )
    nodes, operands = ActiveRecord::Base.connection.select_rows(sql).first.map(&:to_i)
    if operands > MAX_SEARCH_TERM_WORDS || nodes > MAX_SEARCH_TERM_WORDS * 4
      raise Discourse::InvalidParameters.new(I18n.t("search.term_too_long"))
    end

    ts_query
  end

  def self.normalize_tsquery_term!(term)
    unaccent(ensure_bounded_tsquery!(term)).to_s.gsub("?", " ")
  end
  private_class_method :normalize_tsquery_term!

  def self.format_weighted_tsquery_term(normalized, weight_filter, prefix_match: true)
    "'#{escape_string(normalized)}':#{prefix_match ? "*" : ""}#{weight_filter}"
  end
  private_class_method :format_weighted_tsquery_term

  def self.build_tsquery_sql(term, ts_config: nil, joiner: nil)
    ts_config = ActiveRecord::Base.connection.quote(ts_config) if ts_config
    escaped_term = "'#{escape_string(term)}'"
    tsquery = "TO_TSQUERY(#{ts_config || default_ts_config}, #{escaped_term})"
    # PG 14 and up default to using the followed by operator
    # this restores the old behavior
    tsquery = "REGEXP_REPLACE(#{tsquery}::text, '<->|<\\d+>', '&', 'g')::tsquery"
    tsquery = "REPLACE(#{tsquery}::text, '&', '#{escape_string(joiner)}')::tsquery" if joiner
    tsquery
  end
  private_class_method :build_tsquery_sql

  def self.build_validated_tsquery(
    normalized,
    ts_config: nil,
    joiner: nil,
    weight_filter: nil,
    prefix_match: true,
    extra_term: nil,
    extra_weight_filter: nil,
    validated: false
  )
    weighted = format_weighted_tsquery_term(normalized, weight_filter, prefix_match:)
    tsquery = build_tsquery_sql(weighted, ts_config:, joiner:)
    validate_tsquery_operands!(tsquery, normalized) if !validated && normalized.present?

    if extra_term.present?
      tsquery =
        append_bounded_tsquery_term(
          base_tsquery: tsquery,
          base_weighted: weighted,
          base_term: normalized,
          term: extra_term,
          weight_filter: extra_weight_filter,
          ts_config:,
          joiner:,
          prefix_match:,
        )
    end

    tsquery
  end
  private_class_method :build_validated_tsquery

  def self.validate_tsquery_operands!(tsquery, normalized)
    upper_bound = max_ascii_tsquery_operands(normalized)
    return if upper_bound && upper_bound <= MAX_SEARCH_TERM_WORDS

    if ts_query_operand_count(tsquery) > MAX_SEARCH_TERM_WORDS
      raise Discourse::InvalidParameters.new(I18n.t("search.term_too_long"))
    end
  end
  private_class_method :validate_tsquery_operands!

  def self.append_bounded_tsquery_term(
    base_tsquery:,
    base_weighted:,
    base_term:,
    term:,
    weight_filter:,
    ts_config: nil,
    joiner: nil,
    prefix_match: true
  )
    bounded = bound_tsquery_term(unaccent(bound_tsquery_term(term)))
    return base_tsquery if bounded.blank?

    base_bound = max_ascii_tsquery_operands(base_term)
    term_bound = max_ascii_tsquery_operands(bounded)

    if base_bound && term_bound
      remaining_budget = MAX_SEARCH_TERM_WORDS - base_bound
      if remaining_budget >= term_bound
        combined =
          "#{base_weighted} & #{format_weighted_tsquery_term(bounded, weight_filter, prefix_match:)}"
        return build_tsquery_sql(combined, ts_config:, joiner:)
      elsif remaining_budget > 0
        kept = take_ascii_words_within_budget(bounded, remaining_budget)
        if kept.present?
          combined =
            "#{base_weighted} & #{format_weighted_tsquery_term(kept, weight_filter, prefix_match:)}"
          return build_tsquery_sql(combined, ts_config:, joiner:)
        end
      end
    end

    candidate =
      "#{base_weighted} & #{format_weighted_tsquery_term(bounded, weight_filter, prefix_match:)}"
    candidate_sql = build_tsquery_sql(candidate, ts_config:, joiner:)
    combined_operands = ts_query_operand_count(candidate_sql)
    return candidate_sql if combined_operands <= MAX_SEARCH_TERM_WORDS

    words = bounded.split
    remaining = words.length - (combined_operands - MAX_SEARCH_TERM_WORDS)
    return base_tsquery if remaining <= 0

    trimmed =
      "#{base_weighted} & #{format_weighted_tsquery_term(words.first(remaining).join(" "), weight_filter, prefix_match:)}"
    trimmed_sql = build_tsquery_sql(trimmed, ts_config:, joiner:)
    ts_query_operand_count(trimmed_sql) <= MAX_SEARCH_TERM_WORDS ? trimmed_sql : base_tsquery
  end
  private_class_method :append_bounded_tsquery_term

  def self.take_ascii_words_within_budget(term, budget)
    used = 0
    kept = []

    term.split.each do |word|
      word_bound = max_ascii_tsquery_operands(word)
      break if used + word_bound > budget

      used += word_bound
      kept << word
    end

    kept.join(" ")
  end
  private_class_method :take_ascii_words_within_budget

  def self.max_ascii_tsquery_operands(term)
    str = term.to_s
    return 0 if str.empty?
    return nil if !str.ascii_only?

    str.scan(/[A-Za-z0-9]+/).size + str.count("-")
  end
  private_class_method :max_ascii_tsquery_operands

  def self.ts_query_operand_count(tsquery)
    nodes = ActiveRecord::Base.connection.select_value("SELECT NUMNODE(#{tsquery})").to_i
    (nodes + 1) / 2
  end
  private_class_method :ts_query_operand_count

  def self.escape_string(term)
    PG::Connection.escape_string(term).gsub('\\', '\\\\\\')
  end

  def ts_query(ts_config = nil, weight_filter: nil, prefix_match: true)
    config_key = ts_config || Search.ts_config
    cache_key = [config_key, @term]
    @validated_ts_configs ||= Set.new
    @ts_query_cache ||= {}
    @ts_query_cache[
      "#{ts_config || default_ts_config} #{@term} #{weight_filter} #{prefix_match}"
    ] ||= begin
      sql =
        Search.send(
          :build_validated_tsquery,
          unaccented_term.to_s,
          ts_config: ts_config,
          weight_filter: weight_filter,
          prefix_match: prefix_match,
          validated: @validated_ts_configs.include?(cache_key),
        )
      @validated_ts_configs << cache_key
      sql
    end
  end

  # double wrapping so we get correct row numbers
  def wrap_rows(query)
    "SELECT *, row_number() over() row_number FROM (#{query.to_sql}) xxx"
  end

  def aggregate_post_queries(opts)
    min_id =
      if SiteSetting.search_recent_regular_posts_offset_post_id > 0
        if %w[all_topics private_message].include?(opts[:type_filter]) ||
             @matched_advanced_filter_names.any? { |name|
               [BEFORE_ADVANCED_FILTER_NAME, AFTER_ADVANCED_FILTER_NAME].include?(name)
             }
          0
        else
          SiteSetting.search_recent_regular_posts_offset_post_id
        end
      else
        # This is kept around for backwards compatibility.
        # TODO: Drop this code path after Discourse 2.7 has been released.
        Search.min_post_id
      end

    min_or_max = @order == :latest ? "max" : "min"

    query =
      if @order == :likes
        # likes are a pain to aggregate so skip
        posts_query(limit, type_filter: opts[:type_filter]).select("topics.id", "posts.post_number")
      else
        posts_query(limit, aggregate_search: true, type_filter: opts[:type_filter]).select(
          "topics.id",
          "#{min_or_max}(posts.post_number) post_number",
        ).group("topics.id")
      end

    if min_id > 0
      low_set = query.dup.where("post_search_data.post_id < ?", min_id)
      high_set = query.where("post_search_data.post_id >= ?", min_id)

      return high_set, low_set
    end

    [query]
  end

  def leading_topics_sql(query, type_filter)
    return if @search_context.is_a?(User)

    if @order == :latest && !@in_title
      latest_topics_sql(query)
    elsif !@order && type_filter != "private_messages" && enough_title_matches?
      title_matches_sql(query)
    end
  end

  def title_matches_sql(query)
    candidates = <<~SQL
      #{title_match_topics_sql}
      UNION ALL
      SELECT prioritized_topics.id
      FROM topics prioritized_topics
      WHERE prioritized_topics.deleted_at IS NULL
        AND prioritized_topics.archetype <> '#{Archetype.private_message}'
        AND prioritized_topics.category_id IN (
          SELECT id FROM categories WHERE search_priority = #{Searchable::PRIORITIES[:very_high]}
        )
    SQL

    priority = "MAX(#{category_search_priority})"

    rank_candidates(query, candidates:, outranks_others: <<~SQL)
      #{priority} > #{DEFAULT_CATEGORY_SEARCH_PRIORITY} OR (
        #{priority} = #{DEFAULT_CATEGORY_SEARCH_PRIORITY} AND MAX(#{exact_title_ranking}) > 0
      )
    SQL
  end

  def latest_topics_sql(query)
    since =
      Post
        .order(created_at: :desc)
        .offset(LATEST_CANDIDATE_POSTS)
        .limit(1)
        .pluck(Arel.sql("posts.created_at::text"))
        .first
    return if !since

    rank_candidates(query, candidates: <<~SQL, outranks_others: <<~SQL)
      SELECT topic_id FROM posts WHERE deleted_at IS NULL AND created_at >= '#{since}'
    SQL
      MAX(posts.created_at) >= '#{since}'
    SQL
  end

  def rank_candidates(query, candidates:, outranks_others:)
    rows =
      ActiveRecord::Base.connection.select_rows(
        query
          .where("topics.id IN (#{candidates})")
          .select("(#{outranks_others}) AS outranks_others")
          .to_sql,
      )

    return if rows.size < limit || !rows.all? { |_, _, outranks| outranks }

    values =
      rows
        .map
        .with_index(1) do |(topic_id, post_number, _), index|
          "(#{topic_id}, #{post_number}, #{index})"
        end
    "SELECT * FROM (VALUES #{values.join(", ")}) AS ranked(id, post_number, row_number)"
  end

  def aggregate_posts(post_sql)
    posts_scope(posts_eager_loads(Post)).joins(
      "JOIN (#{post_sql}) x ON x.id = posts.topic_id AND x.post_number = posts.post_number",
    ).order("row_number")
  end

  def aggregate_search(opts = {})
    added = 0

    aggregate_post_queries(opts).each do |query|
      break if added >= limit

      aggregate_posts(leading_topics_sql(query, opts[:type_filter]) || wrap_rows(query)).each do |p|
        @results.add(p)
        added += 1
      end
    end
  end

  def private_messages_search
    raise Discourse::InvalidAccess.new("anonymous can not search PMs") unless @guardian.user

    aggregate_search(type_filter: "private_messages")
  end

  def all_topics_search
    aggregate_search(type_filter: "all_topics")
  end

  def topic_search
    if @search_context.is_a?(Topic)
      posts =
        posts_scope(posts_eager_loads(posts_query(limit))).where(
          "posts.topic_id = ?",
          @search_context.id,
        )

      posts.each { |post| @results.add(post) }
    elsif @all_posts
      posts = posts_scope(posts_eager_loads(posts_query(limit)))
      posts.each { |post| @results.add(post) }
    else
      aggregate_search
    end
  end

  def posts_eager_loads(query)
    query = query.includes(:user, :post_search_data)
    query = query.includes(:localizations) if SiteSetting.content_localization_enabled
    topic_eager_loads = [{ category: :parent_category }]

    topic_eager_loads << :tags if SiteSetting.tagging_enabled
    topic_eager_loads << :localizations if SiteSetting.content_localization_enabled

    Search.custom_topic_eager_loads.each do |custom_loads|
      next unless custom_loads[:enabled].call
      topic_eager_loads.concat(
        custom_loads[:tables] || custom_loads[:block].call(search_pms: @search_pms).to_a,
      )
    end

    query.includes(topic: topic_eager_loads)
  end

  # Limited for performance reasons since `TS_HEADLINE` is slow when the text
  # document is too long.
  MAX_LENGTH_FOR_HEADLINE = 2500

  def posts_scope(default_scope = Post.all)
    if SiteSetting.use_pg_headlines_for_excerpt
      search_term =
        if @term.present?
          bounded_term = Search.bound_tsquery_term(@term)
          Search.validate_plainto_tsquery!(bounded_term)
          Search.escape_string(bounded_term)
        end
      ts_config = default_ts_config

      default_scope
        .joins("INNER JOIN post_search_data pd ON pd.post_id = posts.id")
        .joins("INNER JOIN topics t1 ON t1.id = posts.topic_id")
        .select(
          "TS_HEADLINE(
            #{ts_config},
            t1.fancy_title,
            PLAINTO_TSQUERY(#{ts_config}, '#{search_term}'),
            'StartSel=''<span class=\"#{HIGHLIGHT_CSS_CLASS}\">'', StopSel=''</span>'', HighlightAll=true'
          ) AS topic_title_headline",
          "TS_HEADLINE(
            #{ts_config},
            LEFT(
              TS_HEADLINE(
                #{ts_config},
                LEFT(pd.raw_data, #{MAX_LENGTH_FOR_HEADLINE}),
                PLAINTO_TSQUERY(#{ts_config}, '#{search_term}'),
                'ShortWord=0, MaxFragments=1, MinWords=50, MaxWords=51, StartSel='''', StopSel='''''
              ),
              #{Search::GroupedSearchResults::BLURB_LENGTH}
            ),
            PLAINTO_TSQUERY(#{ts_config}, '#{search_term}'),
            'HighlightAll=true, StartSel=''<span class=\"#{HIGHLIGHT_CSS_CLASS}\">'', StopSel=''</span>'''
          ) AS headline",
          "LEFT(pd.raw_data, 50) AS leading_raw_data",
          "RIGHT(pd.raw_data, 50) AS trailing_raw_data",
          default_scope.arel.projections,
        )
    else
      default_scope
    end
  end

  def log_query?(readonly_mode)
    SiteSetting.log_search_queries? && @opts[:search_type].present? && !readonly_mode &&
      @opts[:type_filter] != "exclude_topics"
  end

  def trigger_user_search_event(readonly_mode)
    return if @clean_term.blank?
    return if @opts[:search_type].blank?
    return if readonly_mode
    return if @opts[:type_filter] == "exclude_topics"

    DiscourseEvent.trigger(:user_search, @clean_term, continue_on_error: true)
  end

  def filter_short_terms(term_string)
    return "" if term_string.blank?

    min_length = min_search_term_length
    # Split on spaces but respect quoted phrases
    terms = term_string.reverse.scan(/(?:"[^"]*(?:"|\z)|\S)+/).reverse.map(&:reverse)

    # Keep quoted phrases regardless of length, filter others by min_length
    valid_terms = terms.select { |t| t.start_with?('"') || t.length >= min_length }

    valid_terms.join(" ")
  end

  def min_search_term_length
    return @opts[:min_search_term_length] if @opts[:min_search_term_length]

    if SiteSetting.search_tokenize_chinese
      return SiteSetting.defaults.get("min_search_term_length", "zh_CN")
    end

    if SiteSetting.search_tokenize_japanese
      return SiteSetting.defaults.get("min_search_term_length", "ja")
    end

    SiteSetting.min_search_term_length
  end
end
