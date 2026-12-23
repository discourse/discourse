# frozen_string_literal: true

module DiscourseSolved
  class AcceptedAnswerCache
    DATA_KEY = "settings"
    GENERATION_KEY = "generation"

    Settings =
      Data.define(
        :enable_accepted_answers,
        :notify_on_staff_accept_solved,
        :empty_box_on_unsolved,
        :shared_issues_enabled,
        :auto_close_hours,
      ) do
        alias_method :enable_accepted_answers?, :enable_accepted_answers
        alias_method :notify_on_staff_accept_solved?, :notify_on_staff_accept_solved
        alias_method :empty_box_on_unsolved?, :empty_box_on_unsolved
        alias_method :shared_issues_enabled?, :shared_issues_enabled
      end

    CacheData = Data.define(:settings, :allowed)

    DEFAULT_SETTINGS =
      Settings.new(
        enable_accepted_answers: false,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: false,
        shared_issues_enabled: true,
        auto_close_hours: 0,
      )

    @cache = DistributedCache.new("allowed_accepted")

    def self.reset_accepted_answer_cache(after_commit: true)
      @cache.clear(after_commit:)
    end

    def self.clear_local_cache!
      @cache.hash.clear
    end

    def self.settings_for(category_id)
      return DEFAULT_SETTINGS if category_id.blank?

      fetch.settings[category_id] || DEFAULT_SETTINGS
    end

    # Unused here, but other plugins may call it.
    def self.allowed
      fetch.allowed
    end

    def self.allowed?(category_id)
      settings_for(category_id).enable_accepted_answers
    end

    def self.empty_box_on_unsolved?(category_id)
      settings_for(category_id).empty_box_on_unsolved
    end

    def self.shared_issues_enabled?(category_id)
      settings_for(category_id).shared_issues_enabled
    end

    def self.fetch
      store = @cache.hash
      cached = store[DATA_KEY]
      return cached if cached

      # Avoid caching uncommitted rows visible only to an open transaction.
      return load_cache_data if in_transaction?

      # Stored process-locally; invalidations distribute via @cache.clear, which
      # wipes GENERATION_KEY so a build racing with an invalidation is discarded.
      token = (store[GENERATION_KEY] ||= Object.new)
      data = load_cache_data

      if store[GENERATION_KEY].equal?(token)
        store[DATA_KEY] = data
        store.delete(DATA_KEY) if !store[GENERATION_KEY].equal?(token)
      end

      data
    end
    private_class_method :fetch

    def self.in_transaction?
      ActiveRecord::Base.connection.transaction_open? && DB.transaction_open?
    end
    private_class_method :in_transaction?

    def self.load_cache_data
      settings = {}
      allowed_ids = Set.new

      DiscourseSolved::CategorySetting
        .pluck(
          :category_id,
          :enable_accepted_answers,
          :notify_on_staff_accept_solved,
          :empty_box_on_unsolved,
          :shared_issues_enabled,
          :auto_close_hours,
        )
        .each do |row|
          category_id,
          enable_accepted_answers,
          notify_on_staff_accept_solved,
          empty_box_on_unsolved,
          shared_issues_enabled,
          auto_close_hours =
            row
          settings[category_id] = Settings.new(
            enable_accepted_answers:,
            notify_on_staff_accept_solved:,
            empty_box_on_unsolved:,
            shared_issues_enabled:,
            auto_close_hours:,
          )
          allowed_ids << category_id if enable_accepted_answers
        end

      CacheData.new(settings: settings.freeze, allowed: allowed_ids.freeze)
    end
    private_class_method :load_cache_data
  end
end
