# frozen_string_literal: true

class WordWatcher
  REPLACEMENT_LETTER = CGI.unescape_html("&#9632;")
  CACHE_VERSION = 5
  GENERATION_KEY = "generation"
  JS_ACTIONS = %i[replace link censor].freeze
  private_constant :JS_ACTIONS
  MAX_INNER_WILDCARD_LENGTH = 20
  MAX_INNER_WILDCARDS = 2
  MAX_WILDCARD_COMBINATIONS = (MAX_INNER_WILDCARD_LENGTH + 1)**MAX_INNER_WILDCARDS

  def initialize(raw)
    @raw = raw
  end

  @cache_enabled = true

  def self.enable_cache
    @cache_enabled = true
  end

  def self.disable_cache
    @cache_enabled = false
    @compiled_regexps_cache&.hash&.clear
  end

  def self.cache_enabled?
    @cache_enabled
  end

  def self.compiled_regexps_cache
    @compiled_regexps_cache ||= DistributedCache.new("word_watcher_compiled_regexps")
  end
  private_class_method :compiled_regexps_cache

  def self.cache_key(action)
    "watched-words-list:v#{CACHE_VERSION}:#{action}"
  end

  # Runs after commit so other workers cannot rebuild from pre-update rows
  # once the cache has been invalidated.
  def self.clear_cache!
    DB.after_commit do
      WatchedWord.actions.each { |action, _| Discourse.cache.delete(cache_key(action)) }
      compiled_regexps_cache.clear(after_commit: false)
    end
  end

  def self.js_action?(action)
    action.present? && JS_ACTIONS.include?(action.to_sym)
  end

  def self.words_for_action(action)
    bounded_wildcards = js_action?(action)

    WatchedWord
      .where(action: WatchedWord.actions[action.to_sym])
      .limit(WatchedWord::MAX_WORDS_PER_ACTION)
      .order(:id)
      .pluck(:word, :replacement, :case_sensitive, :html)
      .to_h do |w, r, c, h|
        if bounded_wildcards && wildcard_budget_exceeded?(w)
          Rails.logger.warn(
            "Watched word '#{w}' for #{action} has more than #{MAX_INNER_WILDCARDS} wildcards inside it: it still applies, but each of them now matches at most #{inner_wildcard_length(w)} characters so that matching stays within #{MAX_WILDCARD_COMBINATIONS} wildcard combinations",
          )
        end

        opts = { word: w, replacement: r, case_sensitive: c }.compact
        if h
          opts[:replacement] = self_contained_html(opts[:replacement])
          opts[:html] = true
        end
        [word_to_regexp(w, match_word: false, bounded_wildcards: bounded_wildcards), opts]
      end
  end

  # HTML replacements are concatenated with the surrounding content before
  # sanitization, so they must be balanced for both the sanitizer and an HTML
  # parser. Sanitizing first removes raw-text content the two read differently.
  def self.self_contained_html(html)
    return html if html.blank?

    Nokogiri::HTML5.fragment(PrettyText.sanitize(html)).to_html
  end

  private_class_method :self_contained_html

  def self.words_for_action_exist?(action)
    WatchedWord.where(action: WatchedWord.actions[action.to_sym]).exists?
  end

  def self.cached_words_for_action(action)
    if cache_enabled?
      Discourse
        .cache
        .fetch(cache_key(action), expires_in: 1.day) { words_for_action(action).presence }
    else
      words_for_action(action).presence
    end
  end

  def self.regexps_for_action(action)
    return cached_regexps_for_action(action) if cache_enabled?

    build_regexps_for_action(action)
  end

  def self.cached_regexps_for_action(action)
    key = "regexps:#{action}:#{SiteSetting.watched_words_regular_expressions?}"
    fetch_from_compiled_cache(key) do
      build_regexps_for_action(action, words: words_for_action(action).presence)
    end
  end
  private_class_method :cached_regexps_for_action

  def self.build_regexps_for_action(action, words: cached_words_for_action(action))
    return if words.blank?

    bounded_wildcards = js_action?(action)

    words
      .each_with_object({}) do |(_, attrs), hash|
        regexp = word_to_regexp(attrs[:word], bounded_wildcards: bounded_wildcards)
        begin
          Regexp.new(regexp)
          hash[regexp] = attrs.freeze
        rescue RegexpError => e
          Rails.logger.warn(
            "Watched word '#{attrs[:word]}' has invalid regex '#{regexp}' for #{action}: #{e.message}",
          )
        end
      end
      .freeze
  end
  private_class_method :build_regexps_for_action

  # This regexp is run in miniracer, and the client JS app
  # Make sure it is compatible with major browsers when changing
  def self.compiled_regexps_for_action(action, raise_errors: false)
    return cached_compiled_regexps_for_action(action) if cache_enabled? && !raise_errors

    build_compiled_regexps_for_action(action, raise_errors: raise_errors)
  end

  # Values are built straight from the database, never from the Redis word
  # list, which a concurrent miss can repopulate with pre-commit rows right
  # after a clear. They are stored in this process only; invalidation is what
  # gets distributed. The generation token is wiped
  # by any clear, so a build that started before a clear never outlives it.
  def self.fetch_from_compiled_cache(key)
    store = compiled_regexps_cache.hash
    return store[key] if store.key?(key)

    token = (store[GENERATION_KEY] ||= Object.new)
    value = yield
    if store[GENERATION_KEY].equal?(token)
      store[key] = value
      store.delete(key) if !store[GENERATION_KEY].equal?(token)
    end
    value
  end
  private_class_method :fetch_from_compiled_cache

  def self.cached_compiled_regexps_for_action(action)
    key = "#{action}:#{SiteSetting.watched_words_regular_expressions?}"
    fetch_from_compiled_cache(key) do
      build_compiled_regexps_for_action(
        action,
        raise_errors: false,
        words: words_for_action(action).presence,
      ).freeze
    end
  end
  private_class_method :cached_compiled_regexps_for_action

  def self.build_compiled_regexps_for_action(
    action,
    raise_errors: false,
    words: cached_words_for_action(action)
  )
    return [] if words.blank?

    bounded_wildcards = js_action?(action)

    words
      .values
      .group_by { |attrs| attrs[:case_sensitive] ? :case_sensitive : :case_insensitive }
      .map do |group_key, attrs_list|
        words = attrs_list.map { |attrs| attrs[:word] }

        # Compile all watched words into a single regular expression
        regexp =
          words
            .map do |word|
              r =
                word_to_regexp(
                  word,
                  match_word: SiteSetting.watched_words_regular_expressions?,
                  bounded_wildcards: bounded_wildcards,
                )
              begin
                r if Regexp.new(r)
              rescue RegexpError => e
                raise if raise_errors
                Rails.logger.warn(
                  "Watched word '#{word}' has invalid regex '#{r}' for #{action}: #{e.message}",
                )
                nil
              end
            end
            .select { |r| r.present? }
            .join("|")

        next if regexp.blank?

        # Add word boundaries to the regexp for regular watched words
        regexp = match_word_regexp(regexp) if !SiteSetting.watched_words_regular_expressions?

        # Add case insensitive flag if needed
        begin
          Regexp.new(regexp, group_key == :case_sensitive ? nil : Regexp::IGNORECASE)
        rescue RegexpError => e
          raise if raise_errors
          Rails.logger.warn(
            "Watched word compilation failed for #{action} (#{group_key}): #{e.message}. Regexp: #{regexp}",
          )
          nil
        end
      end
      .compact
  end
  private_class_method :build_compiled_regexps_for_action

  def self.serialized_regexps_for_action(action)
    compiled_regexps_for_action(action).map { |r| { r.source => { case_sensitive: !r.casefold? } } }
  end

  def self.word_to_regexp(word, match_word: true, bounded_wildcards: false)
    if SiteSetting.watched_words_regular_expressions?
      regexp = word
      regexp = "(#{regexp})" if match_word
      regexp
    else
      # Convert word to regex by escaping special characters in a regexp.
      # Avoid using Regexp.escape because it escapes more characters than
      # it should (for example, whitespaces, dashes, etc)
      regexp = word.gsub(/([.*+?^${}()|\[\]\\])/, '\\\\\1')

      if bounded_wildcards
        regexp = bounded_word_regexp(regexp, word)
      else
        # Convert wildcards to regexp
        regexp = regexp.gsub("\\*", '\S*')
      end

      regexp = match_word_regexp(regexp) if match_word
      regexp
    end
  end

  def self.inner_wildcard_length(word)
    bounded_wildcard_length(inner_wildcards(word))
  end

  def self.wildcard_budget_exceeded?(word)
    return false if SiteSetting.watched_words_regular_expressions?

    inner_wildcards(word) > MAX_INNER_WILDCARDS
  end

  def self.inner_wildcards(word)
    word.to_s.sub(/\A\*/, "").sub(/\*\z/, "").count("*")
  end
  private_class_method :inner_wildcards

  def self.bounded_wildcard_length(count)
    return MAX_INNER_WILDCARD_LENGTH if count <= MAX_INNER_WILDCARDS

    length = MAX_INNER_WILDCARD_LENGTH
    length -= 1 while length > 0 && (length + 1)**count > MAX_WILDCARD_COMBINATIONS
    length
  end
  private_class_method :bounded_wildcard_length

  def self.bounded_word_regexp(regexp, word)
    inner_count = inner_wildcards(word)
    full_inner = bounded_wildcard_length(inner_count)

    return expand_wildcards(regexp, full_inner) if !word.start_with?("*")

    body = regexp.delete_prefix("\\*")
    mid_inner = bounded_wildcard_length(inner_count + 1)
    mid_leading = [
      (MAX_WILDCARD_COMBINATIONS / (mid_inner + 1)**inner_count) - 1,
      MAX_INNER_WILDCARD_LENGTH,
    ].min

    if mid_inner == full_inner
      "(?:(?<!\\S)\\S*|(?<=\\S)\\S{0,#{mid_leading}})#{expand_wildcards(body, full_inner)}"
    else
      start_branch = "(?:(?<!\\S)\\S*)?#{expand_wildcards(body, full_inner)}"
      mid_branch = "(?<=\\S)\\S{1,#{mid_leading}}#{expand_wildcards(body, mid_inner)}"
      "(?:#{start_branch}|#{mid_branch})"
    end
  end
  private_class_method :bounded_word_regexp

  def self.expand_wildcards(regexp, inner_length)
    regexp.gsub(/\\\*(?!\z)/) { "\\S{0,#{inner_length}}" }.gsub("\\*", '\S*')
  end
  private_class_method :expand_wildcards

  def self.censor(html)
    regexps = compiled_regexps_for_action(:censor)
    return html if regexps.blank?

    doc = Nokogiri::HTML5.fragment(html)
    doc.traverse do |node|
      regexps.each do |regexp|
        node.content = censor_text_with_regexp(node.content, regexp) if node.text?
      end
    end

    doc.to_s
  end

  def self.censor_text(text)
    return text if text.blank?

    regexps = compiled_regexps_for_action(:censor)
    return text if regexps.blank?

    regexps.inject(text) { |txt, regexp| censor_text_with_regexp(txt, regexp) }
  end

  def self.replace_text(text)
    return text if text.blank?
    replace(text, :replace)
  end

  def self.replace_link(text)
    return text if text.blank?
    replace(text, :link)
  end

  def self.apply_to_text(text)
    text = censor_text(text)
    text = replace_text(text)
    text = replace_link(text)
    text
  end

  def requires_approval?
    word_matches_for_action?(:require_approval)
  end

  def adds_words_requiring_approval?(previous_text)
    return false if !requires_approval?

    previous = self.class.new(previous_text).words_requiring_approval.tally
    words_requiring_approval.tally.any? { |word, count| count > previous.fetch(word, 0) }
  end

  def words_requiring_approval
    self
      .class
      .regexps_for_action(:require_approval)
      .to_h
      .flat_map do |source, attrs|
        regexp = Regexp.new(source, attrs[:case_sensitive] ? nil : Regexp::IGNORECASE)
        @raw.to_enum(:scan, regexp).map { [source, $~[0].downcase] }
      end
  end

  def should_flag?
    word_matches_for_action?(:flag)
  end

  def should_block?
    word_matches_for_action?(:block, all_matches: true)
  end

  def should_silence?
    word_matches_for_action?(:silence)
  end

  def word_matches_for_action?(action, all_matches: false)
    regexps = self.class.compiled_regexps_for_action(action)
    return if regexps.blank?

    match_list = []
    regexps.each do |regexp|
      match = regexp.match(@raw)

      if !all_matches
        return match if match
        next
      end

      next if !match

      if SiteSetting.watched_words_regular_expressions?
        set = Set.new
        @raw
          .scan(regexp)
          .each do |m|
            if Array === m
              set.add(m.find(&:present?))
            elsif String === m
              set.add(m)
            end
          end

        matches = set.to_a
      else
        matches = @raw.scan(regexp)
        matches.flatten!
      end

      match_list.concat(matches)
    end

    return if match_list.blank?

    match_list.compact!
    match_list.uniq!
    match_list.sort!
    match_list
  end

  def word_matches_across_actions(actions)
    actions
      .filter_map { |action| word_matches_for_action?(action, all_matches: true) }
      .flatten
      .compact
      .uniq
      .sort
  end

  def word_matches_across_all_actions
    word_matches_across_actions(WatchedWord.actions.keys)
  end

  def word_matches?(word, case_sensitive: false)
    options = case_sensitive ? nil : Regexp::IGNORECASE
    Regexp.new(WordWatcher.word_to_regexp(word), options).match?(@raw)
  end

  def self.replace_text_with_regexp(text, regexp, replacement)
    return text if !regexp.match?(text)

    text.gsub(regexp) do |match|
      prefix = ""
      # match may be prefixed with a non-word character from the non-capturing group
      # Ensure this isn't replaced if watched words regular expression is disabled.
      if !SiteSetting.watched_words_regular_expressions? && (match[0] =~ /\W/) != nil
        prefix = "#{match[0]}"
      end

      "#{prefix}#{replacement}"
    end
  end

  private_class_method :replace_text_with_regexp

  def self.censor_text_with_regexp(text, regexp)
    text.gsub(regexp) do |match|
      # the regex captures leading whitespaces
      padding = match.size - match.lstrip.size
      if padding > 0
        match[0..padding - 1] + REPLACEMENT_LETTER * (match.size - padding)
      else
        REPLACEMENT_LETTER * match.size
      end
    end
  end

  private_class_method :censor_text_with_regexp

  SPACELESS_SCRIPTS = {
    "Han" => "\\u4E00-\\u9FFF\\u3400-\\u4DBF",
    "Hiragana" => "\\u3040-\\u309F",
    "Katakana" => "\\u30A0-\\u30FF",
    "Hangul" => "\\uAC00-\\uD7AF",
    "Thai" => "\\u0E00-\\u0E7F",
    "Lao" => "\\u0E80-\\u0EFF",
    "Myanmar" => "\\u1000-\\u109F",
    "Khmer" => "\\u1780-\\u17FF",
    "Tibetan" => "\\u0F00-\\u0FFF",
  }.values.join

  WORD_CHARS = "[\\p{L}\\p{M}\\p{N}\\p{Pc}]"

  def self.match_word_regexp(regexp)
    s = SPACELESS_SCRIPTS
    w = WORD_CHARS
    leading = "(?:(?<!#{w})|(?<=[#{s}])|(?=[#{s}]))"
    trailing = "(?:(?!#{w})|(?=[#{s}])|(?<=[#{s}]))"
    "#{leading}(#{regexp})#{trailing}"
  end

  private_class_method :match_word_regexp

  def self.replace(text, watch_word_type)
    pairs =
      if cache_enabled?
        cached_replace_regexps_for_action(watch_word_type)
      else
        build_replace_regexps(regexps_for_action(watch_word_type))
      end
    return text if pairs.blank?

    pairs.reduce(text) do |t, (regexp, replacement)|
      replace_text_with_regexp(t, regexp, replacement)
    end
  end
  private_class_method :replace

  def self.cached_replace_regexps_for_action(action)
    key = "replace_pairs:#{action}:#{SiteSetting.watched_words_regular_expressions?}"
    fetch_from_compiled_cache(key) do
      regexps = build_regexps_for_action(action, words: words_for_action(action).presence)
      build_replace_regexps(regexps).freeze
    end
  end
  private_class_method :cached_replace_regexps_for_action

  def self.build_replace_regexps(regexps)
    return [] if regexps.blank?

    regexps.map do |word_regexp, attrs|
      case_flag = attrs[:case_sensitive] ? nil : Regexp::IGNORECASE
      [Regexp.new(word_regexp, case_flag), attrs[:replacement]].freeze
    end
  end
  private_class_method :build_replace_regexps
end
