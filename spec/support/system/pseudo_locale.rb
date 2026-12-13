# frozen_string_literal: true

# With `SYSTEM_SPEC_LOCALE=pseudo` the site stays English, but every English
# translation is wrapped in markers ("⟦Reply⟧"), on the server and in the
# browser. A system spec that compares against English text then fails, while
# one that builds its expectation with `I18n.t` passes. Formats are left alone,
# so dates, numbers and plurals behave like in English.
module PseudoLocale
  START = "⟦"
  FINISH = "⟧"

  # Automatic group names can't contain the markers, so they get a suffix.
  GROUP_NAME_SUFFIX = "_zz"

  # Subtrees that hold date, time and number formats instead of text.
  UNMARKED_PATHS = [
    %w[dates],
    %w[datetime_formats],
    %w[date],
    %w[time],
    %w[datetime],
    %w[number],
    %w[i18n],
    %w[js dates],
    %w[js number],
  ].freeze

  def self.enabled?
    ENV["SYSTEM_SPEC_LOCALE"] == "pseudo"
  end

  def self.mark(value, path = [])
    case value
    when Hash
      value.to_h do |key, child|
        child_path = [*path, key.to_s]
        [key, unmarked?(child_path) ? child : mark(child, child_path)]
      end
    when Array
      value.map { |item| mark(item, path) }
    when String
      return "#{value}#{GROUP_NAME_SUFFIX}" if path[0..1] == %w[groups default_names]
      # Surrounding whitespace stays outside, where pages and specs strip it.
      leading, text, trailing = value.match(/\A(\s*)(.*?)(\s*)\z/m).captures
      text.empty? ? value : "#{leading}#{START}#{text}#{FINISH}#{trailing}"
    else
      value
    end
  end

  def self.unmarked?(path)
    key = path.last
    key == "format" || key == "formats" || key.end_with?("_format") || UNMARKED_PATHS.include?(path)
  end

  module Backend
    def store_translations(locale, data, options = EMPTY_HASH)
      data = PseudoLocale.mark(data) if locale.to_s == "en"
      super
    end
  end

  module ClientTranslations
    def translations_for(locale_str, no_fallback: false)
      super.to_h do |locale, translations|
        [locale, locale.to_s == "en" ? PseudoLocale.mark(translations) : translations]
      end
    end
  end
end

if PseudoLocale.enabled?
  I18n::Backend::DiscourseI18n.prepend(PseudoLocale::Backend)
  JsLocaleHelper.singleton_class.prepend(PseudoLocale::ClientTranslations)
  I18n.reload!
  JsLocaleHelper.clear_cache!

  RSpec.configure do |config|
    config.before(:each, type: :system) do |example|
      skip("English only, runs in the English run") if example.metadata[:english_only]
    end
  end
end
