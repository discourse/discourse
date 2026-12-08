# frozen_string_literal: true

# This patch performs 2 functions
#
# 1. It caches all translations which drastically improves
#    translation performance in an LRU cache
#
# 2. It patches I18n so it only loads the translations it needs
#    on demand
#
# This patch depends on the convention that locale yml files must be named [locale_name].yml

module I18n
  # this accelerates translation a tiny bit (halves the time it takes)
  class << self
    alias_method :translate_no_cache, :translate
    alias_method :exists_no_cache?, :exists?
    alias_method :reload_no_cache!, :reload!
    alias_method :locale_no_cache=, :locale=

    LRU_CACHE_SIZE = 400

    def init_accelerator!(overrides_enabled: true)
      @overrides_enabled = overrides_enabled
      reserve_key(:overrides)
      execute_reload
    end

    def reload!
      @requires_reload = true
    end

    def clear_cached_overrides!
      @overrides_by_site = {}
    end

    LOAD_MUTEX = Mutex.new

    def load_locale(locale)
      locale = locale.to_sym
      LOAD_MUTEX.synchronize do
        return if @loaded_locales.include?(locale)

        if @loaded_locales.empty?
          # load all rb files
          I18n.backend.load_translations(I18n.load_path.grep(/\.rb\z/))

          # load plural rules from plugins
          DiscoursePluginRegistry.locales.each do |plugin_locale, options|
            if options[:plural]
              I18n.backend.store_translations(plugin_locale, i18n: { plural: options[:plural] })
            end
          end
        end

        # load it
        I18n.backend.load_translations(I18n.load_path.grep(/\.#{Regexp.escape locale}\.yml\z/))

        if Discourse.allow_dev_populate? || Rails.env.local?
          I18n.backend.load_translations(
            I18n.load_path.grep(%r{.*faker.*/#{Regexp.escape locale}\.yml\z}),
          )
          I18n.backend.load_translations(
            I18n.load_path.grep(%r{.*faker.*/#{Regexp.escape locale}/.*\.yml\z}),
          )
        end

        @loaded_locales << locale
      end
    end

    def ensure_all_loaded!
      I18n.fallbacks[locale].each { |l| ensure_loaded!(l) }
    end

    def search(query, opts = {})
      execute_reload if @requires_reload

      locale = (opts[:locale] || config.locale).to_sym
      load_locale(locale) if @loaded_locales.exclude?(locale)

      results = {}
      regexp = I18n::Backend::DiscourseI18n.create_search_regexp(query)

      if opts[:only_untranslated]
        target = opts[:backend] || backend

        target_strings = target.search(locale, query)
        override_strings = overrides_by_locale(locale)
        all_locale_strings = target_strings.merge(override_strings)
        original_strings = target.search(:en, query)
        untranslated =
          original_strings.reject { |key, value| all_locale_strings.key?(key) || !value.present? }
        add_if_matches(untranslated, results, regexp)
      elsif opts[:only_overridden]
        add_if_matches(overrides_by_locale(locale), results, regexp)
      else
        target = opts[:backend] || backend

        I18n.fallbacks[locale].reverse_each do |fallback|
          add_if_matches(target.search(fallback, query), results, regexp)
          add_if_matches(overrides_by_locale(fallback), results, regexp)
        end
      end

      results
    end

    def add_if_matches(translations, results, regexp)
      translations.each { |key, value| results[key] = value if key =~ regexp || value =~ regexp }
    end

    def ensure_loaded!(locale)
      locale = locale.to_sym
      @loaded_locales ||= []
      load_locale(locale) if @loaded_locales.exclude?(locale)
    end

    # In some environments such as migrations we don't want to use overrides.
    # Use this to disable them over a block of ruby code
    def overrides_disabled
      @overrides_enabled = false
      yield
    ensure
      @overrides_enabled = true
    end

    class MissingTranslation
    end

    def translate_no_override(key, options, locale = nil)
      # note we skip cache for :format and :count
      should_raise = false

      if options && !options.empty?
        if options.size == 1 && options.key?(:locale)
          locale ||= options[:locale]
          should_raise = Rails.application.config.i18n[:raise_on_missing_translations]
        else
          dup_options = options.dup
          should_raise =
            dup_options.delete(:raise) ||
              Rails.application.config.i18n[:raise_on_missing_translations]
          opt_locale = dup_options.delete(:locale)
          locale ||= opt_locale
          return translate_no_cache(key, **options) if !dup_options.empty?
        end
      else
        should_raise = Rails.application.config.i18n[:raise_on_missing_translations]
      end

      locale = (locale || config.locale).to_sym

      @caches_by_backend ||= {}
      by_locale = (@caches_by_backend[config.backend.object_id] ||= {})
      lru = (by_locale[locale] ||= LruRedux::ThreadSafeCache.new(LRU_CACHE_SIZE))

      val =
        lru.getset(key) do
          translate_no_cache(key, locale: locale, raise: true).freeze
        rescue I18n::MissingTranslationData
          MissingTranslation
        end

      if val != MissingTranslation
        val
      elsif should_raise
        raise I18n::MissingTranslationData.new(locale, key)
      else
        -"Translation missing: #{locale}.#{key}"
      end
    end

    def overrides_by_locale(locale)
      raw = raw_overrides_by_locale(locale)
      raw ? raw.with_indifferent_access : {}
    end

    def translate(key = nil, *args)
      execute_reload if @requires_reload

      if args.empty?
        options = nil
        locale = config.locale.to_sym
      else
        options = args.last.is_a?(Hash) ? args.pop : nil
        locale = (options ? (options[:locale] || config.locale) : config.locale).to_sym
      end

      load_locale(locale) if @loaded_locales.exclude?(locale)

      if @overrides_enabled && !GlobalSetting.skip_db?
        has_count = options ? options.has_key?(:count) : false
        key_str = nil
        overrides = nil

        I18n.fallbacks[locale].each do |l|
          raw = raw_overrides_by_locale(l)
          next if !raw || raw.empty?

          key_str ||= key.is_a?(Symbol) ? key.name : key.to_s
          if has_count || raw.key?(key_str)
            overrides ||= {}
            overrides[l] = raw.with_indifferent_access
          end
        end

        if overrides
          no_options =
            !options || options.empty? || (options.size == 1 && options.has_key?(:locale))
          key_str ||= key.is_a?(Symbol) ? key.name : key.to_s

          # Shortcut if the current locale has an override and there are no options.
          if no_options && (override = overrides.dig(locale, key_str))
            return override
          end

          opts_with_overrides = options ? options.dup : {}
          opts_with_overrides[:overrides] = overrides

          # I18n likes to use throw...
          catch(:exception) { return backend.translate(locale, key, opts_with_overrides) }
        end
      end

      translate_no_override(key, options, locale)
    end

    alias_method :t, :translate

    def exists?(key, locale = nil)
      execute_reload if @requires_reload

      locale ||= config.locale
      locale = locale.to_sym
      load_locale(locale) if @loaded_locales.exclude?(locale)
      exists_no_cache?(key, locale)
    end

    def locale=(value)
      value = value.to_sym
      execute_reload if @requires_reload
      self.locale_no_cache = value
    end

    private

    def raw_overrides_by_locale(locale)
      return nil if !@overrides_enabled || GlobalSetting.skip_db?
      locale = locale.to_sym

      execute_reload if @requires_reload

      site = RailsMultisite::ConnectionManagement.current_db
      by_site = @overrides_by_site[site]
      return by_site[locale] if by_site && by_site.has_key?(locale)

      by_site ||= {}
      translations_overrides =
        TranslationOverride.where(locale: locale).pluck(:translation_key, :value)

      if translations_overrides.empty?
        by_site[locale] = {}
      else
        by_locale = (by_site[locale] = {})
        translations_overrides.each { |tuple| by_locale[tuple[0]] = tuple[1] }
      end

      @overrides_by_site[site] = by_site
      by_site[locale]
    rescue ActiveRecord::StatementInvalid => e
      if PG::UndefinedTable === e.cause || PG::UndefinedColumn === e.cause
        nil
      else
        raise
      end
    end

    RELOAD_MUTEX = Mutex.new

    def execute_reload
      RELOAD_MUTEX.synchronize do
        return unless @requires_reload

        @loaded_locales = []
        @cache = nil
        @caches_by_backend = nil
        clear_cached_overrides!

        reload_no_cache!
        ensure_all_loaded!

        @requires_reload = false
      end
    end
  end
end
