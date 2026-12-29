# frozen_string_literal: true

require_relative "../navigation_destination"

require "digest/sha1"
require "fileutils"
require "plugin/metadata"
require "auth"

class Plugin::CustomEmoji
  CACHE_KEY = "plugin-emoji"

  def self.cache_key
    @@cache_key ||= CACHE_KEY
  end

  def self.emojis
    @@emojis ||= {}
  end

  def self.clear_cache
    @@cache_key = CACHE_KEY
    @@emojis = {}
    @@translations = {}
  end

  def self.register(name, url, group = Emoji::DEFAULT_GROUP)
    @@cache_key = Digest::SHA1.hexdigest(cache_key + name + group)[0..10]
    new_group = emojis[group] || {}
    new_group[name] = url
    emojis[group] = new_group
  end

  def self.unregister(name, group = Emoji::DEFAULT_GROUP)
    emojis[group].delete(name)
  end

  def self.translations
    @@translations ||= {}
  end

  def self.translate(from, to)
    @@cache_key = Digest::SHA1.hexdigest(cache_key + from)[0..10]
    translations[from] = to
  end
end

class Plugin::Instance
  attr_accessor :path, :metadata
  attr_reader :admin_route, :admin_login_route

  # Memoized array readers
  %i[
    assets
    initializers
    javascripts
    locales
    service_workers
    styles
    themes
    csp_extensions
    asset_filters
  ].each do |att|
    class_eval %Q{
      def #{att}
        @#{att} ||= []
      end
    }
  end

  def root_dir
    return if Rails.env.production?
    File.dirname(path)
  end

  def resolved_dir
    @resolved_dir ||=
      if File.symlink?(root_dir)
        File.expand_path(File.readlink(root_dir), "#{Rails.root.join("plugins")}")
      else
        root_dir
      end
  end

  def seed_data
    @seed_data ||= ActiveSupport::HashWithIndifferentAccess.new({})
  end

  def seed_fu_filter(filter = nil)
    @seed_fu_filter = filter
  end

  # This method returns Core stats + stats registered by plugins
  def self.stats
    Stat.all_stats
  end

  def self.find_all(parent_path)
    allowed = GlobalSetting.plugins_to_load
    [].tap do |plugins|
      # also follows symlinks - http://stackoverflow.com/q/357754
      Dir["#{parent_path}/*/plugin.rb"].sort.each do |path|
        next if allowed && !allowed.include?(File.basename(File.dirname(path)))
        plugins << parse_from_source(path)
      end
    end
  end

  def self.parse_from_source(path)
    source = File.read(path)
    metadata = Plugin::Metadata.parse(source)
    new(metadata, path)
  end

  def initialize(metadata = nil, path = nil)
    @metadata = metadata
    @path = path
    @idx = 0
  end

  # Keys can only be lowercase letters
  # Example usage:
  #   plugin.register_anonymous_cache_key :onlylowercase do
  #     @request.cookies["cookie_name"].present? ? "1" : "0"
  #   end
  def register_anonymous_cache_key(key, &block)
    key_method = "key_#{key}"
    add_to_class(Middleware::AnonymousCache::Helper, key_method, &block)
    Middleware::AnonymousCache.cache_key_segments[key] = key_method
    Middleware::AnonymousCache.compile_key_builder
  end

  def add_admin_route(label, location, opts = {})
    @admin_route = {
      label: label,
      location: location,
      use_new_show_route: opts.fetch(:use_new_show_route, false),
      auto_generated: false,
    }
  end

  def full_admin_route
    route = admin_route

    if route.blank?
      return if !any_settings? || has_only_enabled_setting?
      route = default_admin_route
    end

    route
      .slice(:location, :label, :use_new_show_route, :auto_generated)
      .tap do |admin_route|
        path = admin_route[:use_new_show_route] ? "show" : admin_route[:location]
        admin_route[:full_location] = "adminPlugins.#{path}"
      end
  end

  # Deprecated: plugin settings always use horizontal rows now.
  def use_horizontal_settings_form(_enabled)
    Discourse.deprecate(
      "use_horizontal_settings_form is deprecated and does nothing: plugin settings always use horizontal rows. Remove the call.",
      since: "2026.12.0",
    )
  end

  def any_settings?
    configurable? && plugin_settings.values.length.positive?
  end

  def has_only_enabled_setting?
    any_settings? && plugin_settings.values.one?
  end

  def plugin_settings
    @plugin_settings ||= SiteSetting.plugins.select { |_, plugin_name| plugin_name == name }
  end

  def deprecate_setting(old_setting, new_setting, override, drom_from)
    setting = [old_setting, new_setting, override, drom_from]
    reloadable_patch do
      SiteSettings::DeprecatedSettings::SETTINGS << setting
      SiteSetting.setup_deprecated_method(*setting)
    end
  end

  def configurable?
    true
  end

  def visible?
    configurable? && !@hidden
  end

  def enabled?
    return false if !configurable?
    @enabled_site_setting ? SiteSetting.get(@enabled_site_setting) : true
  end

  delegate :name, to: :metadata

  def humanized_name
    (setting_category_name || name).sub(/\Adiscourse[\s\-_]+/i, "").tr("-_", "  ").upcase_first
  end

  def add_to_serializer(
    serializer,
    attr,
    deprecated_respect_plugin_enabled = nil,
    respect_plugin_enabled: true,
    include_condition: nil,
    &block
  )
    if !deprecated_respect_plugin_enabled.nil?
      Discourse.deprecate(
        "add_to_serializer's respect_plugin_enabled argument should be passed as a keyword argument",
      )
      respect_plugin_enabled = deprecated_respect_plugin_enabled
    end

    if attr.to_s.starts_with?("include_")
      Discourse.deprecate(
        "add_to_serializer should not be used to directly override include_*? methods. Use the include_condition keyword argument instead",
      )
    end

    reloadable_patch do |plugin|
      base =
        begin
          "#{serializer.to_s.classify}Serializer".constantize
        rescue StandardError
          "#{serializer}Serializer".constantize
        end

      # we have to work through descendants cause serializers may already be baked and cached
      ([base] + base.descendants).each do |klass|
        unless attr.to_s.start_with?("include_")
          klass.attributes(attr)

          if respect_plugin_enabled || include_condition
            # Don't include serialized methods if the plugin is disabled
            klass.public_send(:define_method, "include_#{attr}?") do
              next false if respect_plugin_enabled && !plugin.enabled?
              next instance_exec(&include_condition) if include_condition
              true
            end
          end
        end

        klass.public_send(:define_method, attr, &block)
      end
    end
  end

  def register_modifier(modifier_name, &blk)
    DiscoursePluginRegistry.register_modifier(self, modifier_name, &blk)
  end

  # Adds per-request data to PreloadStore under "<plugin name>:<key>".
  # The block receives the request's guardian and returns a JSON-serializable
  # value, or nil to omit the entry. Disabled plugins are skipped.
  def register_preloaded_data(key, &block)
    raise ArgumentError, "register_preloaded_data requires a block" if !block

    DiscoursePluginRegistry.register_preloaded_data_callback(
      { key: "#{name}:#{key}", callback: block },
      self,
    )
  end

  # Register a handler for an action initiated by an anonymous user, to be
  # replayed against their account after they authenticate. See AnonymousAction.
  def register_anonymous_action(type, &block)
    reloadable_patch { AnonymousAction.register(type, &block) }
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def add_report(
    name,
    exclude_from_dashboard: false,
    admin_only: false,
    admin_only_related_items: false,
    &block
  )
    reloadable_patch do |plugin|
      Report.add_report(
        name,
        exclude_from_dashboard:,
        admin_only:,
        admin_only_related_items:,
        &block
      )
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def replace_flags(settings: ::FlagSettings.new, score_type_names: [])
    Discourse.deprecate(
      "replace flags should not be used as flags were moved to the database. Instead, a flag record should be added to the database. Alternatively, soon, the admin will be able to do this in the admin panel.",
    )
    next_flag_id = ReviewableScore.types.values.max + 1

    yield(settings, next_flag_id) if block_given?

    reloadable_patch do |plugin|
      ::PostActionType.replace_flag_settings(settings)
      ::ReviewableScore.reload_types
      ::ReviewableScore.add_new_types(score_type_names)
    end
  end

  def allow_staff_user_custom_field(field)
    DiscoursePluginRegistry.register_staff_user_custom_field(field, self)
  end

  def allow_public_user_custom_field(field)
    DiscoursePluginRegistry.register_public_user_custom_field(field, self)
  end

  def register_editable_topic_custom_field(field, staff_only: false)
    if staff_only
      DiscoursePluginRegistry.register_staff_editable_topic_custom_field(field, self)
    else
      DiscoursePluginRegistry.register_public_editable_topic_custom_field(field, self)
    end
  end

  def register_editable_user_custom_field(field, staff_only: false)
    if staff_only
      DiscoursePluginRegistry.register_staff_editable_user_custom_field(field, self)
    else
      DiscoursePluginRegistry.register_self_editable_user_custom_field(field, self)
    end
  end

  # Lets users save a `UserOption` attribute added by the plugin. Ignores plugin.enabled?
  def register_editable_user_option(name)
    DiscoursePluginRegistry.editable_user_options << name
  end

  def register_editable_group_custom_field(field)
    DiscoursePluginRegistry.register_editable_group_custom_field(field, self)
  end

  # Allows to define custom filter utilizing the user's input.
  # Ensure proper input sanitization before using it in a query.
  #
  # Example usage:
  #   add_filter_custom_filter("word_count") do |scope, value, guardian|
  #     scope.where(word_count: value) if guardian.admin?
  #   end
  def add_filter_custom_filter(name, &block)
    DiscoursePluginRegistry.register_custom_filter_mapping({ name => block }, self)
  end

  # Allows to define custom "status:" filter. Example usage:
  #   register_custom_filter_by_status("foobar") do |scope|
  #     scope.where("word_count = 42")
  #   end
  def register_custom_filter_by_status(status, &block)
    reloadable_patch do
      TopicsFilter.add_filter_by_status(status, enabled: method(:enabled?), &block)
    end
  end

  # Allows to define custom search order. Example usage:
  #   Search.advanced_order(:chars) do |posts|
  #     posts.reorder("(SELECT LENGTH(raw) FROM posts WHERE posts.topic_id = subquery.topic_id) DESC")
  #   end
  def register_search_advanced_order(trigger, &block)
    reloadable_patch { Search.advanced_order(trigger, enabled: method(:enabled?), &block) }
  end

  # Allows to define custom search filters. Example usage:
  #   Search.advanced_filter(/^min_chars:(\d+)$/) do |posts, match|
  #     posts.where("(SELECT LENGTH(p2.raw) FROM posts p2 WHERE p2.id = posts.id) >= ?", match.to_i)
  #   end
  def register_search_advanced_filter(trigger, &block)
    reloadable_patch { Search.advanced_filter(trigger, enabled: method(:enabled?), &block) }
  end

  # Allows to define TopicView posts filters. Example usage:
  #   TopicView.advanced_filter do |posts, opts|
  #     posts.where(wiki: true)
  #   end
  def register_topic_view_posts_filter(trigger, &block)
    reloadable_patch { TopicView.add_custom_filter(trigger, enabled: method(:enabled?), &block) }
  end

  # Allows to add more user IDs to the list of preloaded users. This can be
  # useful to efficiently change the list of posters or participants.
  # Example usage:
  #   register_topic_list_preload_user_ids do |topics, user_ids, topic_list|
  #     user_ids << Discourse::SYSTEM_USER_ID
  #   end
  def register_topic_list_preload_user_ids(&block)
    reloadable_patch { TopicList.on_preload_user_ids(enabled: method(:enabled?), &block) }
  end

  # Preloads a user custom field for the users serialized by `/user-cards.json`,
  # so it can be read while serializing them without N+1 queries. It is not
  # added to the response.
  #
  # The field is preloaded under its string name, so read it with a string key
  # (`user.custom_fields["field_name"]`). A symbol key raises a NotPreloadedError.
  #
  # @param field [String, Symbol] The name of the user custom field.
  #
  # @example
  #   register_user_cards_preloaded_custom_field(:card_theme)
  #
  # @return [void]
  def register_user_cards_preloaded_custom_field(field)
    DiscoursePluginRegistry.register_user_cards_preloaded_custom_field(field.to_s, self)
  end

  # Allows plugins to load data for all the users serialized by `/user-cards.json`
  # at once, instead of querying per user in their serializer attributes. The
  # block runs after core has preloaded the users' associations and custom fields.
  #
  # @yieldparam users [Array<User>] The users that will be serialized.
  # @yieldparam guardian [Guardian] The guardian of the requesting user.
  #
  # @example
  #   add_to_class(:user, :muted_by_current_user=) { |muted| @muted_by_current_user = muted }
  #   add_to_class(:user, :muted_by_current_user) { @muted_by_current_user }
  #
  #   register_user_cards_preloader do |users, guardian|
  #     next if guardian.anonymous?
  #
  #     muted_ids = guardian.user.muted_users.where(id: users.map(&:id)).pluck(:id)
  #     users.each { |user| user.muted_by_current_user = muted_ids.include?(user.id) }
  #   end
  #
  # @return [void]
  def register_user_cards_preloader(&block)
    DiscoursePluginRegistry.register_user_cards_preloader(block, self)
  end

  # Allow to eager load additional tables in Search. Useful to avoid N+1 performance problems.
  # Example usage:
  #   register_search_topic_eager_load do |opts|
  #     %i(example_table)
  #   end
  # OR
  #   register_search_topic_eager_load(%i(example_table))
  def register_search_topic_eager_load(tables = nil, &block)
    reloadable_patch { Search.custom_topic_eager_load(tables, enabled: method(:enabled?), &block) }
  end

  # Request a new size for topic thumbnails
  # Will respect plugin enabled setting is enabled
  # Size should be an array with two elements [max_width, max_height]
  def register_topic_thumbnail_size(size)
    if !(size.kind_of?(Array) && size.length == 2)
      raise ArgumentError.new("Topic thumbnail dimension is not valid")
    end
    DiscoursePluginRegistry.register_topic_thumbnail_size(size, self)
  end

  # Register a callback to add custom payload to Site#categories
  # Example usage:
  #   register_site_categories_callback do |categories|
  #     categories.each do |category|
  #       category[:some_field] = 'test'
  #     end
  #   end
  def register_site_categories_callback(&block)
    reloadable_patch { Site.add_categories_callbacks(enabled: method(:enabled?), &block) }
  end

  # Add a category parameter that includes both controller param permission
  # and transactional callback. This allows plugins to extend category updates
  # with custom logic that runs within the same database transaction.
  #
  # The callback block receives the category instance and the parameter value.
  # If the callback raises an exception, the entire category update will be rolled back.
  #
  # Example usage:
  #   register_category_update_param_with_callback(:custom_label) do |category, value|
  #     category.upsert_custom_fields("custom_label" => value)
  #   end
  #
  def register_category_update_param_with_callback(param_name, &callback)
    reloadable_patch do |plugin|
      DiscoursePluginRegistry.category_update_param_with_callback[param_name] = {
        plugin: plugin,
        callback: callback,
      }
    end
  end

  # Accept a scalar bot[<param_name>] when admins create a bot. The callback receives the bot
  # and the value inside the creation transaction; raising rolls the creation back.
  def register_bot_creation_param(param_name, &callback)
    reloadable_patch do |plugin|
      DiscoursePluginRegistry.bot_creation_params[param_name] = { plugin:, callback: }
    end
  end

  def register_upload_unused(&block)
    reloadable_patch { Upload.add_unused_callback(&block) }
  end

  def register_upload_in_use(&block)
    reloadable_patch { Upload.add_in_use_callback(&block) }
  end

  # Registers a category custom field to be loaded when rendering a category list
  # Example usage:
  #   register_preloaded_category_custom_fields("custom_field")
  def register_preloaded_category_custom_fields(field)
    reloadable_patch { Site.preloaded_category_custom_fields << field }
  end

  def register_category_type(klass)
    Categories::TypeRegistry.register(klass, plugin_identifier: metadata.name)
  end

  def register_problem_check(klass)
    DiscoursePluginRegistry.register_problem_check(klass, self)
  end

  # Title and description are server translation keys. Paths omit the installation
  # base path; availability is evaluated for the requesting Guardian on each lookup.
  def register_navigation_destination(id, path:, title:, description:, keywords: [], &available)
    destination =
      NavigationDestination.new(
        id: "#{name}:#{id}",
        path: path,
        title: title,
        description: description,
        keywords: keywords,
        &available
      )
    DiscoursePluginRegistry.register_navigation_destination(destination, self)
  end

  def register_upcoming_change_conditional_display(setting_name, &block)
    raise ArgumentError, "block is required" if block.blank?

    DiscoursePluginRegistry.register_upcoming_change_conditional_display_callback(
      { setting_name: setting_name.to_sym, callback: block },
      self,
    )
  end

  def custom_avatar_column(column)
    reloadable_patch do |plugin|
      UserLookup.lookup_columns << column
      UserLookup.lookup_columns.uniq!
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def add_body_class(class_name)
    reloadable_patch { |plugin| ::ApplicationHelper.extra_body_classes << class_name }
  end

  def rescue_from(exception, &block)
    reloadable_patch { |plugin| ::ApplicationController.rescue_from(exception, &block) }
  end

  # Extend a class but check that the plugin is enabled
  # for class methods use `add_class_method`
  def add_to_class(class_name, attr, &block)
    reloadable_patch do |plugin|
      klass =
        begin
          class_name.to_s.classify.constantize
        rescue StandardError
          class_name.to_s.constantize
        end
      hidden_method_name = :"#{attr}_without_enable_check"
      klass.public_send(:define_method, hidden_method_name, &block)

      klass.public_send(:define_method, attr) do |*args, **kwargs|
        public_send(hidden_method_name, *args, **kwargs) if plugin.enabled?
      end
    end
  end

  # Adds a class method to a class, respecting if plugin is enabled
  def add_class_method(klass_name, attr, &block)
    reloadable_patch do |plugin|
      klass =
        begin
          klass_name.to_s.classify.constantize
        rescue StandardError
          klass_name.to_s.constantize
        end

      hidden_method_name = :"#{attr}_without_enable_check"
      klass.public_send(:define_singleton_method, hidden_method_name, &block)

      klass.public_send(:define_singleton_method, attr) do |*args, **kwargs|
        public_send(hidden_method_name, *args, **kwargs) if plugin.enabled?
      end
    end
  end

  def add_model_callback(klass_name, callback, options = {}, &block)
    reloadable_patch do |plugin|
      klass =
        begin
          klass_name.to_s.classify.constantize
        rescue StandardError
          klass_name.to_s.constantize
        end

      # generate a unique method name
      method_name = "#{plugin.name}_#{klass.name}_#{callback}#{@idx}".underscore
      @idx += 1
      hidden_method_name = :"#{method_name}_without_enable_check"
      klass.public_send(:define_method, hidden_method_name, &block)

      klass.public_send(callback, **options) do |*args, **kwargs|
        public_send(hidden_method_name, *args, **kwargs) if plugin.enabled?
      end

      hidden_method_name
    end
  end

  # Add a post_custom_fields_allowlister block to the TopicView, respecting if the plugin is enabled
  def topic_view_post_custom_fields_allowlister(&block)
    reloadable_patch do |plugin|
      ::TopicView.add_post_custom_fields_allowlister do |user, topic|
        plugin.enabled? ? block.call(user, topic) : []
      end
    end
  end

  # Allows to add additional user_ids to the list of people notified when doing a post revision
  def add_post_revision_notifier_recipients(&block)
    reloadable_patch do |plugin|
      ::PostActionNotifier.add_post_revision_notifier_recipients do |post_revision|
        plugin.enabled? ? block.call(post_revision) : []
      end
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def add_preloaded_group_custom_field(field)
    reloadable_patch { |plugin| ::Group.preloaded_custom_field_names << field }
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def add_preloaded_topic_list_custom_field(field)
    reloadable_patch { |plugin| ::TopicList.preloaded_custom_fields << field }
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def add_preloaded_category_list_topic_custom_field(field)
    reloadable_patch { |plugin| ::CategoryList.preloaded_topic_custom_fields << field }
  end

  # Add a permitted_create_param to Post, respecting if the plugin is enabled
  def add_permitted_post_create_param(name, type = :string)
    reloadable_patch do |plugin|
      ::Post.plugin_permitted_create_params[name] = { plugin: plugin, type: type }
    end
  end

  # Add a permitted_update_param to Post, respecting if the plugin is enabled
  def add_permitted_post_update_param(attribute, &block)
    reloadable_patch do |plugin|
      ::Post.plugin_permitted_update_params[attribute] = { plugin: plugin, handler: block }
    end
  end

  # Add a permitted_param to Group, respecting if the plugin is enabled
  # Used in GroupsController#update and Admin::GroupsController#create
  def register_group_param(param)
    DiscoursePluginRegistry.register_group_param(param, self)
  end

  # Add a custom callback for search to Group
  # Callback is called in UsersController#search_users
  # Block takes groups and optional current_user
  # For example:
  # plugin.register_groups_callback_for_users_search_controller_action(:admins_filter) do |groups, user|
  #   groups.where(name: "admins")
  # end
  def register_groups_callback_for_users_search_controller_action(callback, &block)
    if DiscoursePluginRegistry.groups_callback_for_users_search_controller_action.key?(callback)
      raise "groups_callback_for_users_search_controller_action callback already registered"
    end

    DiscoursePluginRegistry.groups_callback_for_users_search_controller_action[callback] = block
  end

  def reloadable_patch(plugin = self)
    if Rails.env.development? && defined?(ActiveSupport::Reloader)
      unloaded = false
      ActiveSupport::Reloader.before_class_unload { unloaded = true }
      ActiveSupport::Reloader.to_prepare do
        next if !unloaded

        # reload the patch
        yield plugin
        unloaded = false
      end
    end

    # apply the patch
    yield plugin
  end

  # Add validation method but check that the plugin is enabled
  def validate(klass, name, &block)
    class_name = klass.to_s.classify

    reloadable_patch do |plugin|
      klass = class_name.constantize
      klass.public_send(:define_method, name, &block)
      klass.validate(name, if: -> { plugin.enabled? })
    end
  end

  # will make sure all the assets this plugin needs are registered
  def generate_automatic_assets!
    paths = []
    assets = []

    automatic_assets.each do |path, contents|
      write_asset(path, contents)
      paths << path
      assets << [path, nil, directory_name]
    end

    delete_extra_automatic_assets(paths)

    assets
  end

  def add_directory_column(column_name, query:, icon: nil)
    validate_directory_column_name(column_name)

    DiscourseEvent.on("before_directory_refresh") do
      DirectoryColumn.find_or_create_plugin_directory_column(
        column_name: column_name,
        icon: icon,
        query: query,
      )
    end
  end

  def delete_extra_automatic_assets(good_paths)
    return unless Dir.exist? auto_generated_path

    filenames = good_paths.map { |f| File.basename(f) }
    # nuke old files
    Dir.foreach(auto_generated_path) do |p|
      next if %w[. ..].include?(p)
      next if filenames.include?(p)
      File.delete(auto_generated_path + "/#{p}")
    end
  end

  def ensure_directory(path)
    dirname = File.dirname(path)
    FileUtils.mkdir_p(dirname) unless File.directory?(dirname)
  end

  def directory
    File.dirname(path)
  end

  # Spike: the features and tabs this plugin adds to
  # the new admin navigation, from config/admin_features.yml. Read whether or
  # not the plugin is enabled, so a disabled feature can be switched back on.
  #
  #   sections:                    # sections of its own, after core's, for
  #   - { id: polls-manage, icon: chart-bar } # a core group's page (`groups:`)
  #   features:                    # features of their own
  #   - section: spaces            # an admin IA section id
  #     after: tags                # or `before:`; last if neither
  #     item: { id: polls, icon: chart-bar, plugin: poll, toggle_setting: poll_enabled }
  #                                # what the switch can't be turned on without
  #                                # leads the first tab in a Set up card:
  #                                # `setup_settings: []`, or `setup_feature:`,
  #                                # a feature that has to be on first;
  #                                # a shortcut to a tab takes a `status_setting`
  #                                # instead: its card says Off, the tab switches it;
  #                                # `stats: true` shows its summary's numbers above its
  #                                # page of cards; `tiles: [{ heading:, tabs: [] }]`
  #                                # groups the cards (`registry.headings`);
  #                                # `heading:` puts the feature's own card under one
  #     tabs:
  #     - id: overview             # when register_admin_feature_summary is used
  #       overview: true
  #     - id: settings             # shows the settings placed on it (`admin_tab`)
  #     - id: reports              # or opens one of the plugin's admin routes
  #       route: adminPlugins.show.poll-reports
  #       route_models: [poll]
  #       moderator: true          # moderators can use it too
  #   tabs:                        # tabs on an existing feature
  #   - { section: writing, item: composer, after: formatting, tab: { id: polls } }
  #   settings_tab: composer/polls # where config/settings.yml's settings sit
  #                                # (at `common`) unless they name an admin_tab
  #   redirects:                   # old admin URLs → their new page
  #   - { from: /admin/plugins/poll, to: /admin/features/polls/settings }
  #
  # Names and descriptions are strings looked up by id:
  # `admin_js.admin.new_navigation.registry.items.<item_id>.{name,description}`
  # and `…registry.tabs.<item_id>.<tab_id>.name` (`-` becomes `_`).
  def admin_features
    @admin_features ||= AdminFeatures.load(File.join(directory, "config", "admin_features.yml"))
  end

  # Spike: what the Overview tab of one of this plugin's features shows (see
  # AdminFeatureSummaries); `class_name` names an AdminFeatureSummaries::Base.
  def register_admin_feature_summary(feature, class_name)
    AdminFeatureSummaries.register(feature, class_name)
  end

  def auto_generated_path
    File.dirname(path) << "/auto_generated"
  end

  def after_initialize(&block)
    initializers << block
  end

  def commit_hash
    git_repo.latest_local_commit
  end

  def commit_url
    return if commit_hash.blank?
    "#{git_repo.url}/commit/#{commit_hash}"
  end

  def preinstalled?
    return @preinstalled if defined?(@preinstalled)
    @preinstalled = !File.exist?(File.join(directory, ".git"))
  end

  def git_repo
    @git_repo ||= GitRepo.new(directory, name)
  end

  def discourse_owned?
    return false if commit_hash.blank?
    parsed_commit_url = UrlHelper.relaxed_parse(commit_url)
    return false if parsed_commit_url.blank? || parsed_commit_url.path.blank?
    github_org = parsed_commit_url.path.split("/")[1]
    (github_org == "discourse" || github_org == "discourse-org") &&
      parsed_commit_url.host == "github.com"
  end

  # A proxy to `DiscourseEvent.on` which does nothing if the plugin is disabled
  def on(event_name, &block)
    DiscourseEvent.on(event_name) { |*args, **kwargs| block.call(*args, **kwargs) if enabled? }
  end

  # A proxy to `DiscourseEvent.on(:site_setting_changed)` triggered when the plugin enabled setting specified by
  # `enabled_site_setting` value is changed, including when the plugin is turned off.
  #
  # It is useful when the plugin needs to perform tasks like properly clearing caches when enabled/disabled
  # note it will not be triggered when a plugin is installed/uninstalled by adding/removing its code
  def on_enabled_change(&block)
    event_proc =
      Proc.new do |setting_name, old_value, new_value|
        block.call(old_value, new_value) if setting_name == @enabled_site_setting
      end
    DiscourseEvent.on(:site_setting_changed, &event_proc)

    # returns the block to be used for DiscourseEvent.off(:site_setting_changed, &block) for testing purposes
    event_proc
  end

  def notify_after_initialize
    initializers.each do |callback|
      callback.call(self)
    rescue ActiveRecord::StatementInvalid, RuntimeError => e
      # While migrations are pending (e.g. during `db:migrate`), plugin
      # initializers might use models whose tables or enum columns don't exist yet.
      # Tolerate it.
      raise e unless pending_migration_error?(e)
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def register_category_custom_field_type(name, type, max_length: nil)
    reloadable_patch do |plugin|
      Category.register_custom_field_type(name, type, max_length: max_length)
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def register_topic_custom_field_type(name, type, max_length: nil)
    reloadable_patch do |plugin|
      ::Topic.register_custom_field_type(name, type, max_length: max_length)
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def register_post_custom_field_type(name, type, max_length: nil)
    reloadable_patch do |plugin|
      ::Post.register_custom_field_type(name, type, max_length: max_length)
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def register_group_custom_field_type(name, type, max_length: nil)
    reloadable_patch do |plugin|
      ::Group.register_custom_field_type(name, type, max_length: max_length)
    end
  end

  # Applies to all sites in a multisite environment. Ignores plugin.enabled?
  def register_user_custom_field_type(name, type, max_length: nil)
    reloadable_patch do |plugin|
      ::User.register_custom_field_type(name, type, max_length: max_length)
    end
  end

  def register_seedfu_fixtures(paths)
    paths = [paths] if !paths.kind_of?(Array)
    SeedFu.fixture_paths.concat(paths)
  end

  def register_seedfu_filter(filter = nil)
    DiscoursePluginRegistry.register_seedfu_filter(filter)
  end

  def listen_for(event_name)
    return unless respond_to?(event_name)
    DiscourseEvent.on(event_name, &method(event_name))
  end

  def register_css(style)
    styles << style
  end

  def register_javascript(js)
    javascripts << js
  end

  def register_svg_icon(icon)
    DiscoursePluginRegistry.register_svg_icon(icon)
  end

  # Registers a block returning icon names to include in the SVG sprite. Use this
  # instead of `register_svg_icon` when the names are only known at runtime, such
  # as when they are chosen by admins and stored in the database. The block is
  # called while the sprite is built, so it must not run at boot, and its result
  # is scoped to the current site.
  #
  # Call `SvgSprite.expire_cache` when the underlying data changes.
  def register_svg_icon_source(&block)
    DiscoursePluginRegistry.register_svg_icon_source(block, self)
  end

  # Registers a source of extra SVG symbols, such as icons stored in the
  # database. Unlike the sprites in a plugin's `svg-icons` directory, a symbol
  # is only added to the SVG sprite when one of the sprite's icons uses it.
  #
  # The source must respond to:
  #
  # - `symbols(icon_ids)`, returning a hash of the requested names it has to
  #   their `<symbol>` markup.
  # - `search_icon_ids(keyword, limit:)`, returning up to `limit` of its icon
  #   names that contain `keyword`, ignoring case, sorted in byte order. The
  #   keyword is blank when the icon picker lists every icon.
  #
  # Both are called while the sprite is built or searched, so they must not run
  # at boot, and their results are scoped to the current site.
  #
  # Call `SvgSprite.expire_cache` when the underlying data changes.
  def register_svg_symbol_source(source)
    DiscoursePluginRegistry.register_svg_symbol_source(source, self)
  end

  def extend_content_security_policy(extension)
    csp_extensions << extension
  end

  # Register a block to run when adding css and js assets
  # Two arguments will be passed: (type, request)
  # Type is :css or :js. `request` is an instance of Rack::Request
  # When using this, make sure to consider the effect on AnonymousCache
  def register_asset_filter(&blk)
    asset_filters << blk
  end

  # Initializers run on matching requests even when the plugin is disabled.
  def load_assets_when_disabled(&condition)
    @load_assets_when_disabled = condition
  end

  def assets_enabled?(request)
    return true if enabled?
    return false unless request && @load_assets_when_disabled && configurable?

    @load_assets_when_disabled.call(request)
  end

  # @option opts [String] :name
  # @option opts [String] :nativeName
  # @option opts [String] :fallbackLocale
  # @option opts [Hash] :plural
  def register_locale(locale, opts = {})
    locales << [locale, opts]
  end

  def register_custom_html(hash)
    DiscoursePluginRegistry.custom_html.merge!(hash)
  end

  def register_html_builder(name, &block)
    plugin = self
    DiscoursePluginRegistry.register_html_builder(name) do |*args, **kwargs|
      block.call(*args, **kwargs) if plugin.enabled?
    end
  end

  def register_email_poller(poller)
    DiscoursePluginRegistry.register_mail_poller(poller) if enabled?
  end

  def register_asset(file, opts = nil)
    raise <<~ERROR if file.end_with?(".hbs", ".handlebars")
        [#{name}] Handlebars templates are not supported. Use `.gjs` files under `assets/javascripts`.
      ERROR

    raise <<~ERROR if file.start_with?("javascripts/") && file.end_with?(".js", ".ts", ".gts")
        [#{name}] Javascript files under `assets/javascripts` are automatically included in JS bundles.
        Manual register_asset calls should be removed. (attempted to add #{file})
      ERROR

    if opts && opts == :vendored_core_pretty_text
      full_path = DiscoursePluginRegistry.core_asset_for_name(file)
    else
      full_path = File.dirname(path) << "/assets/" << file
    end

    assets << [full_path, opts, directory_name]
  end

  def register_service_worker(file, opts = nil)
    service_workers << [File.join(File.dirname(path), "assets", file), opts]
  end

  def register_seed_data(key, value)
    seed_data[key] = value
  end

  def register_bot_role_return_destination(name, &resolver)
    DiscoursePluginRegistry.register_bot_role_return_destination([name.to_s, resolver], self)
  end

  # The callback receives the first admin after moderation has been granted.
  def register_first_admin_bootstrap(&block)
    DiscoursePluginRegistry.register_first_admin_bootstrap(block, self)
  end

  def register_seed_path_builder(&block)
    DiscoursePluginRegistry.register_seed_path_builder(&block)
  end

  def register_emoji(name, url, group = Emoji::DEFAULT_GROUP)
    name = Emoji.sanitize_emoji_name(name)
    Plugin::CustomEmoji.register(name, url, group)
    Emoji.clear_cache
  end

  def translate_emoji(from, to)
    Plugin::CustomEmoji.translate(from, to)
  end

  def automatic_assets
    css = styles.join("\n")
    js = javascripts.join("\n")

    # Generate an IIFE for the JS
    js = "(function(){#{js}})();" if js.present?

    result = []
    result << [css, "scss"] if css.present?
    result << [js, "js"] if js.present?

    result.map do |asset, extension|
      hash = Digest::SHA1.hexdigest asset
      ["#{auto_generated_path}/plugin_#{hash}.#{extension}", asset]
    end
  end

  # note, we need to be able to parse separately to activation.
  # this allows us to present information about a plugin in the UI
  # prior to activations
  def activate!
    instance_eval File.read(path), path
    if auto_assets = generate_automatic_assets!
      assets.concat(auto_assets)
    end

    register_assets! if assets.present?
    register_locales!
    register_service_workers!

    seed_data.each { |key, value| DiscoursePluginRegistry.register_seed_data(key, value) }

    # Automatically include rake tasks
    Rake.add_rakelib(File.dirname(path) + "/lib/tasks")

    # Automatically include migrations
    migration_paths = ActiveRecord::Tasks::DatabaseTasks.migrations_paths
    migration_paths << File.dirname(path) + "/db/migrate"

    unless Discourse.skip_post_deployment_migrations?
      migration_paths << "#{File.dirname(path)}/#{Discourse::DB_POST_MIGRATE_PATH}"
    end

    public_data = File.dirname(path) + "/public"
    if Dir.exist?(public_data)
      target = Rails.root.to_s + "/public/plugins/"

      FileUtils.mkdir_p(target)
      target << name.gsub(/\s/, "_")

      Discourse::Utils.atomic_ln_s(public_data, target)
    end

    write_extra_js!
    ensure_images_symlink!
  end

  def auth_provider(opts)
    after_initialize do
      provider = Auth::AuthProvider.new

      Auth::AuthProvider.auth_attributes.each do |sym|
        provider.public_send("#{sym}=", opts.delete(sym)) if opts.has_key?(sym)
      end

      DiscoursePluginRegistry.register_auth_provider(provider)
    end
  end

  # shotgun approach to gem loading, in future we need to hack bundler
  #  to at least determine dependencies do not clash before loading
  #
  # Additionally we want to support multiple ruby versions correctly and so on
  #
  # This is a very rough initial implementation
  def gem(name, version, opts = {})
    if metadata.gemfile
      raise "Plugin #{directory_name} declares its gems in a Gemfile, `gem` can't be mixed with that"
    end

    PluginGem.load(path, name, version, opts)
  end

  def hide_plugin
    @hidden = true
  end

  def enabled_site_setting(setting = nil)
    if setting
      @enabled_site_setting = setting
    else
      @enabled_site_setting
    end
  end

  # Site setting areas are a way to group site settings below
  # the setting category level. This is useful for creating focused
  # config areas that update a small selection of settings, and otherwise
  # grouping related settings in the UI.
  def register_site_setting_area(area)
    DiscoursePluginRegistry.site_setting_areas << area
  end

  def register_admin_config_login_route(location)
    DiscoursePluginRegistry.admin_config_login_routes << location
  end

  def javascript_includes
    assets
      .map do |asset, opts|
        next if opts == :vendored_core_pretty_text
        next unless asset =~ DiscoursePluginRegistry::JS_REGEX
        asset
      end
      .compact
  end

  def register_reviewable_type(reviewable_type_class)
    return unless reviewable_type_class < Reviewable
    extend_list_method(Reviewable, :types, reviewable_type_class)
    if reviewable_type_class.method_defined?(:scrub)
      extend_list_method(Reviewable, :scrubbable_types, reviewable_type_class)
    end
  end

  def extend_list_method(klass, method, new_attributes)
    register_name = [klass, method].join("_").underscore
    DiscoursePluginRegistry.define_filtered_register(register_name)
    DiscoursePluginRegistry.public_send(
      "register_#{register_name.singularize}",
      new_attributes,
      self,
    )

    original_method_alias = "__original_#{method}__"
    return if klass.respond_to?(original_method_alias)
    class_name = klass.name
    reloadable_patch do
      klass = class_name.constantize
      klass.singleton_class.alias_method(original_method_alias, method)
      klass.define_singleton_method(method) do
        public_send(original_method_alias) |
          DiscoursePluginRegistry
            .public_send(register_name)
            .flatten
            .map { |item| (item.is_a?(Module) && item.name&.safe_constantize) || item }
      end
    end
  end

  def directory_name
    @directory_name ||= File.dirname(path).split("/").last
  end

  def css_asset_exists?(target = nil)
    DiscoursePluginRegistry.stylesheets_exists?(directory_name, target)
  end

  def js_asset_exists?
    Plugin::JsManager.js_asset_exists?(directory_name)
  end

  def extra_js_asset_exists?
    File.exist?(extra_js_file_path)
  end

  def admin_js_asset_exists?
    Plugin::JsManager.admin_js_asset_exists?(directory_name)
  end

  def test_js_asset_exists?
    Plugin::JsManager.test_js_asset_exists?(directory_name)
  end

  # Receives an array with two elements:
  # 1. A symbol that represents the name of the value to filter.
  # 2. A Proc that takes the existing ActiveRecord::Relation and the value received from the front-end.
  #
  # type_filter accepts an id and filter value for the Type control. reason_filters accepts an
  # array or callable returning ids, names, and filter values for the Reason control.
  def add_custom_reviewable_filter(filter, type_filter: nil, reason_filters: nil)
    reloadable_patch { Reviewable.add_custom_filter(filter) }

    if type_filter
      DiscoursePluginRegistry.register_reviewable_filter_type_option(
        type_filter.merge(filter: filter.first),
        self,
      )
    end

    if reason_filters
      DiscoursePluginRegistry.register_reviewable_filter_reason_registration(
        { filter: filter.first, options: reason_filters },
        self,
      )
    end
  end

  # Register a new API key scope.
  #
  # Example:
  # add_api_key_scope(
  #   :groups,
  #   { delete: { actions: %w[groups#remove_member], path_params: %i[id] } },
  # )
  #
  # Use path_params for resource identifiers selected by the Rails route, and params for intentional
  # query or body restrictions. Query and body values cannot satisfy path_params. Aliases are only
  # for route parameters containing the same literal identifier, or for additional record selectors
  # that must be refused outside the path. All configured restrictions in one scope row must match;
  # use separate rows for alternate identifier systems.
  #
  # Use required_params_for_all_users for scopes that expose a user's private data. Keys for all
  # users must then restrict those parameters, so they cannot reach other users' data by acting as
  # an admin.
  #
  # This scope lets you remove members from a group. Additionally, you can specify which group ids
  # are allowed. Registering an existing resource and action replaces conflicting mapping arrays.
  def add_api_key_scope(resource, action)
    DiscoursePluginRegistry.register_api_key_scope_mapping({ resource => action }, self)
  end

  # Register a new UserApiKey scope, and its allowed routes. Scope will be prefixed
  # with the (parameterized) plugin name followed by a colon.
  #
  # For example, if discourse-awesome-plugin registered this:
  #
  # add_user_api_key_scope(:read_my_route,
  #   methods: :get,
  #   actions: "mycontroller#myaction",
  #   formats: :ics,
  #   params: :testparam
  # )
  #
  # The scope registered would be `discourse-awesome-plugin:read_my_route`
  #
  # Multiple matchers can be attached by supplying an array of parameter hashes
  #
  # See UserApiKeyScope::SCOPES for more examples
  # And lib/route_matcher.rb for the route matching logic
  def add_user_api_key_scope(scope_name, matcher_parameters)
    raise ArgumentError.new("scope_name must be a symbol") if !scope_name.is_a?(Symbol)
    matcher_parameters = [matcher_parameters] if !matcher_parameters.is_a?(Array)

    prefixed_scope_name = :"#{(name || directory_name).parameterize}:#{scope_name}"
    DiscoursePluginRegistry.register_user_api_key_scope_mapping(
      { prefixed_scope_name => matcher_parameters&.map { |m| RouteMatcher.new(**m) } },
      self,
    )
  end

  # Register a primitive exposed through Discourse's MCP server. Registered
  # primitives remain disabled until an admin enables them, unless they pass
  # `default_enabled: true`, which enables them on new sites.
  def register_mcp_tool(identifier, **attributes)
    register_mcp_primitive(:tool, identifier, **attributes)
  end

  def register_mcp_resource_template(identifier, **attributes)
    register_mcp_primitive(:resource_template, identifier, **attributes)
  end

  def register_mcp_prompt(identifier, **attributes)
    register_mcp_primitive(:prompt, identifier, **attributes)
  end

  def register_mcp_primitive(kind, identifier, **attributes)
    configured_availability = attributes.delete(:availability)
    attributes[:provider] ||= name || directory_name
    attributes[:availability] = -> do
      enabled? && (configured_availability.nil? || configured_availability.call)
    end
    DiscourseMcp.registry.public_send("register_#{kind}", identifier, **attributes)
  end

  # Register a route which can be authenticated using an api key or user api key
  # in a query parameter rather than a header. For example:
  #
  # add_api_parameter_route(
  #   methods: :get,
  #   actions: "users#bookmarks",
  #   formats: :ics
  # )
  #
  # See Auth::DefaultCurrentUserProvider::PARAMETER_API_PATTERNS for more examples
  # and Auth::DefaultCurrentUserProvider#api_parameter_allowed? for implementation
  def add_api_parameter_route(methods: nil, actions: nil, formats: nil)
    DiscoursePluginRegistry.register_api_parameter_route(
      RouteMatcher.new(methods: methods, actions: actions, formats: formats),
      self,
    )
  end

  # Register an additional calendar subscription feed that appears in the user's
  # calendar subscription preferences. Each feed needs a name (unique key),
  # user API key scope name, and a lambda that builds the URL given (base_url, user, key).
  #
  # Example:
  #   register_calendar_subscription_feed(
  #     name: "all_events",
  #     scope: "my-plugin:events_calendar",
  #     description_key: "my_plugin.preferences.all_events_description",
  #     url: ->(base_url, user, key) { "#{base_url}/events.ics?user_api_key=#{key}" }
  #   )
  def register_calendar_subscription_feed(name:, scope:, description_key:, url:)
    DiscoursePluginRegistry.register_calendar_subscription_feed(
      { name: name, scope: scope, description_key: description_key, url: url },
      self,
    )
  end

  # Registers a plugin page as an option for the default_homepage site setting.
  # The route is also mounted at `/` when the option is selected, while `path`
  # remains the page's canonical URL for direct navigation.
  #
  # @param id [String, Symbol] stable identifier stored in the site setting
  # @param name [String] client-side translation key used in the admin setting
  # @param path [String, Proc] application path for the homepage, excluding any
  #   subfolder, or a lambda returning one when it depends on settings. A lambda
  #   is resolved when the site data is built; anonymous site data is cached
  #   until a site setting changes, so call `Site.clear_anon_cache!` if the path
  #   depends on anything else.
  # @param route [String] Rails controller action, in `controller#action` form
  # @param anonymous [Boolean] whether logged-out visitors may use this homepage
  # @param server_side [Boolean] whether navigation requires a full page request
  # @param enabled [Proc, nil] site-wide condition for offering this homepage in
  #   the admin setting; while it returns false, a site that selected it falls
  #   back to the top menu homepage
  # @param available [Proc, nil] called with `guardian:` and `request:` (which
  #   may be nil); when it returns false the visitor gets the regular top menu
  #   homepage instead, and a lambda `path` is not sent to them. It runs whenever the homepage is resolved, including on
  #   page loads and topic list requests, so keep it cheap.
  def register_homepage(
    id,
    name:,
    path:,
    route:,
    anonymous: false,
    server_side: false,
    enabled: nil,
    available: nil
  )
    id = id.to_s

    if !id.match?(/\A[a-z0-9][a-z0-9_-]*\z/)
      raise ArgumentError,
            "homepage id must contain only lowercase letters, numbers, underscores, and hyphens"
    end
    raise ArgumentError, "homepage name must be present" if name.blank?
    if !path.respond_to?(:call) && !path.to_s.start_with?("/")
      raise ArgumentError, "homepage path must start with /"
    end
    if !route.to_s.match?(/\A[^#]+#[^#]+\z/)
      raise ArgumentError, "homepage route must use controller#action format"
    end
    if ![true, false].include?(anonymous)
      raise ArgumentError, "homepage anonymous must be true or false"
    end
    if ![true, false].include?(server_side)
      raise ArgumentError, "homepage server_side must be true or false"
    end
    if !enabled.nil? && !enabled.respond_to?(:call)
      raise ArgumentError, "homepage enabled must be callable"
    end
    if !available.nil? && !available.respond_to?(:call)
      raise ArgumentError, "homepage available must be callable"
    end

    registered_ids =
      DiscoursePluginRegistry._raw_homepage_options.map { |entry| entry[:value][:id] }
    core_homepage_ids =
      Discourse.filters.map(&:to_s) + %w[categories custom blank finish_installation]
    if core_homepage_ids.include?(id) || registered_ids.include?(id)
      raise ArgumentError, "homepage id '#{id}' is already registered"
    end

    DiscoursePluginRegistry.register_homepage_option(
      {
        id: id,
        name: name,
        path: path.respond_to?(:call) ? path : path.to_s,
        route: route.to_s,
        anonymous: anonymous,
        server_side: server_side,
        enabled: enabled,
        available: available,
      },
      self,
    )
  end

  # Register a new demon process to be forked by the Unicorn master.
  # The demon_class should inherit from Demon::Base.
  # With great power comes great responsibility - this method should
  # be used with extreme caution. See `config/unicorn.conf.rb`.
  def register_demon_process(demon_class)
    raise "Not a demon class" if !demon_class.ancestors.include?(Demon::Base)
    DiscoursePluginRegistry.demon_processes << demon_class
  end

  def add_permitted_reviewable_param(type, param)
    DiscoursePluginRegistry.register_reviewable_param({ type: type, param: param }, self)
  end

  # Register a new PresenceChannel prefix. See {PresenceChannel.register_prefix}
  # for usage instructions
  def register_presence_channel_prefix(prefix, &block)
    DiscoursePluginRegistry.register_presence_channel_prefix([prefix, block], self)
  end

  # Registers a new email notification filter. Notification is passed into block, and if all
  # filters return `true`, the email notification will be sent.
  def register_email_notification_filter(&block)
    DiscoursePluginRegistry.register_email_notification_filter(block, self)
  end

  # Registers a new push notification filter. User and notification payload are passed into block, and if all
  # filters return `true`, the push notification will be sent.
  def register_push_notification_filter(&block)
    DiscoursePluginRegistry.register_push_notification_filter(block, self)
  end

  # Register a ReviewableScore setting_name associated with a reason.
  # We'll use this to build a site setting link and add it to the reason's translation.
  #
  # If your plugin has a reason translation looking like this:
  #
  #   my_plugin_reason: "This is the reason this post was flagged. See %{link}."
  #
  # And you associate the reason with a setting:
  #
  #   add_reviewable_score_link(:my_plugin_reason, 'a_plugin_setting')
  #
  # We'll generate the following link and attach it to the translation:
  #
  #   <a href="/admin/site_settings/category/all_results?filter=a_plugin_setting">
  #     a plugin setting
  #   </a>
  def add_reviewable_score_link(reason, setting_name)
    DiscoursePluginRegistry.register_reviewable_score_link(
      { reason: reason.to_sym, setting: setting_name },
      self,
    )
  end

  # If your plugin creates notifications, and you'd like to consolidate/collapse similar ones,
  # you're in the right place.
  # This method receives a plan object, which must be an instance of `Notifications::ConsolidateNotifications`.
  #
  # Instead of using `Notification#create!`, you should use `Notification#consolidate_or_save!`,
  # which will automatically pick your plan and apply it, updating an already consolidated notification,
  # consolidating multiple ones, or creating a regular one.
  #
  # The rule object is quite complex. We strongly recommend you write tests to ensure your plugin consolidates notifications correctly.
  #
  # - Threshold and time window consolidation plan: https://github.com/discourse/discourse/blob/main/app/services/notifications/consolidate_notifications.rb
  # - Create a new notification and delete previous versions plan: https://github.com/discourse/discourse/blob/main/app/services/notifications/delete_previous_notifications.rb
  # - Base plans: https://github.com/discourse/discourse/blob/main/app/services/notifications/consolidation_planner.rb
  def register_notification_consolidation_plan(plan)
    if !plan.class.ancestors.include?(Notifications::ConsolidationPlan)
      raise ArgumentError.new("Not a consolidation plan")
    end
    DiscoursePluginRegistry.register_notification_consolidation_plan(plan, self)
  end

  # Allows customizing existing topic-backed static pages, like:
  # faq, tos, privacy (see: StaticController) The block passed to this
  # method has to return a SiteSetting name that contains a topic id.
  #
  #   add_topic_static_page("faq") do |controller|
  #     current_user&.locale == "pl" ? "polish_faq_topic_id" : "faq_topic_id"
  #   end
  #
  # You can also add new pages in a plugin, but remember to add a route,
  # for example:
  #
  #   get "contact" => "static#show", id: "contact"
  def add_topic_static_page(page, options = {}, &blk)
    reloadable_patch { StaticController::CUSTOM_PAGES[page] = blk ? { topic_id: blk } : options }
  end

  def register_email_unsubscribe_option(type, user_option)
    register_email_unsubscriber(type, EmailControllerHelper::UserOptionUnsubscriber)
    DiscoursePluginRegistry.register_email_unsubscribe_option({ type => user_option }, self)
  end

  # Let plugin define custom unsubscribe keys,
  # set custom instance variables on the `EmailController#unsubscribe` action,
  # and describe what unsubscribing for that key does.
  #
  # The method receives a class that inherits from `EmailControllerHelper::BaseEmailUnsubscriber`.
  # Take a look at it to know how to implement your child class.
  #
  # In conjunction with this, you'll have to:
  #
  #  - Register a new connector under app/views/connectors/unsubscribe_options.
  #  We'll include the HTML inside the unsubscribe form, so you can add your fields using the
  #  instance variables you set in the controller previously. When the form is submitted,
  #  it sends the updated preferences to `EmailController#perform_unsubscribe`.
  #
  #  - Your code is responsible for creating the custom key by calling `UnsubscribeKey#create_key_for`.
  def register_email_unsubscriber(type, unsubscriber)
    core_types = [UnsubscribeKey::ALL_TYPE, UnsubscribeKey::DIGEST_TYPE, UnsubscribeKey::TOPIC_TYPE]
    raise ArgumentError.new("Type already exists") if core_types.include?(type)
    if !unsubscriber.ancestors.include?(EmailControllerHelper::BaseEmailUnsubscriber)
      raise ArgumentError.new("Not an email unsubscriber")
    end

    DiscoursePluginRegistry.register_email_unsubscriber({ type => unsubscriber }, self)
  end

  # Allows the plugin to export additional site stats via the About class
  # which will be shown on the /about route. The stats returned by the block
  # should be in the following format (these four keys are _required_):
  #
  # {
  #   last_day: 1,
  #   7_days: 10,
  #   30_days: 100,
  #   count: 1000
  # }
  #
  # Only keys above will be shown on the /about page in the UI,
  # but all stats will be shown on the /about.json route. For example take
  # this usage:
  #
  # register_stat("chat_messages") do
  #   { last_day: 1, "7_days" => 10, "30_days" => 100, count: 1000, previous_30_days: 150 }
  # end
  #
  # In the UI we will show a table like this:
  #
  #               | 24h | 7 days | 30 days | all time|
  # Chat Messages | 1   | 10     | 100     | 1000    |
  #
  # But the JSON will be like this:
  #
  # {
  #   "chat_messages_last_day": 1,
  #   "chat_messages_7_days": 10,
  #   "chat_messages_30_days": 100,
  #   "chat_messages_count": 1000,
  # }
  def register_stat(name, expose_via_api: false, stat_type: nil, &block)
    # We do not want to register and display the same group multiple times.
    if DiscoursePluginRegistry.stats.any? { |stat|
         stat.name == name && stat.stat_type == stat_type
       }
      return
    end

    stat = Stat.new(name, expose_via_api: expose_via_api, stat_type: stat_type, &block)
    DiscoursePluginRegistry.register_stat(stat, self)
  end

  # Registers a KPI tile in the admin dashboard "Highlights" section. The KPI
  # is rendered as a tile linking to /admin/reports/:report.
  #
  # @param type [Symbol] unique identifier for the KPI. Used as the i18n key
  #   (admin.dashboard.highlights.kpi.<type>.label / .tooltip) and to
  #   namespace the percentage-formatting client-side.
  # @param report [String] the underlying Report.find type.
  # @param enabled [Proc] optional gate evaluated on every dashboard build.
  #   Return false to omit the KPI without disabling the plugin entirely.
  def register_admin_dashboard_highlight_kpi(type:, report:, enabled: nil)
    DiscoursePluginRegistry.register_admin_dashboard_highlight_kpi(
      { type: type, report: report, enabled: enabled },
      self,
    )
  end

  # Registers a whole section in the admin dashboard. The matching client-side
  # section component must be registered via the JS
  # `api.registerAdminDashboardSection`.
  #
  # @param id [String] unique section id containing only ASCII
  #   letters, digits, hyphens, and underscores. Matched against the persisted
  #   configuration and the client-side component registry.
  # @param enabled [Proc] optional gate evaluated when assembling the dashboard.
  #   Return false to omit the section (and hide it from the configure menu)
  #   without disabling the plugin entirely — e.g. only when relevant data
  #   exists.
  # @param settings [Hash<String, Class>] optional map of setting key to a
  #   class responding to `.permit` (a strong-params shape) and `.validate`
  #   (raises `Discourse::InvalidParameters` or returns the sanitized value to
  #   persist). Lets the section's own filter selections be saved via
  #   `PUT /admin/dashboard/sections/:id/settings/:key`, the same mechanism
  #   core sections use. A setting inherits the section's own `enabled` gate
  #   rather than declaring its own.
  # @yield [start_date:, end_date:, current_user:] block returning the section's
  #   data hash for the section's dedicated dashboard request.
  def register_admin_dashboard_section(id:, enabled: nil, settings: nil, &loader)
    section_id = id.to_s
    if !section_id.match?(/\A[a-zA-Z0-9_-]+\z/)
      raise ArgumentError,
            "Dashboard section id must contain only ASCII letters, digits, hyphens, and underscores"
    end

    settings&.each_value do |setting|
      if !setting.respond_to?(:permit) || !setting.respond_to?(:validate)
        raise ArgumentError, "#{setting} must respond to .permit and .validate"
      end
    end

    DiscoursePluginRegistry.register_admin_dashboard_section(
      {
        id: section_id,
        enabled: enabled,
        settings: settings&.transform_keys(&:to_s),
        loader: loader,
      },
      self,
    )
  end

  ##
  # Used to register data sources for HashtagAutocompleteService to look
  # up results based on a #hashtag string.
  #
  # @param {Class} klass - Must be a class that implements methods with the following
  # signatures:
  #
  #   Roughly corresponding to a model, this is used as a unique
  #   key for the datasource and is also used when allowing different
  #   contexts to search for and lookup these types. The `category`
  #   and `tag` types are registered by default.
  #   def self.type
  #   end
  #
  #   The FontAwesome icon to use for the data source in the search results
  #   and cooked markdown.
  #   def self.icon
  #   end
  #
  #   @param {Guardian} guardian - Current user's guardian, used for permission-based filtering
  #   @param {Array} slugs - An array of strings that represent slugs to search this type for,
  #                          e.g. category slugs.
  #   @returns {Hash} A hash with the slug as the key and the URL of the record as the value.
  #   def self.lookup(guardian, slugs)
  #   end
  #
  #   @param {Guardian} guardian - Current user's guardian, used for permission-based filtering
  #   @param {String} term - The search term used to filter results
  #   @param {Integer} limit - The number of search results that should be returned by the query
  #   @returns {Array} An Array of HashtagAutocompleteService::HashtagItem
  #   def self.search(guardian, term, limit)
  #   end
  #
  #   @param {Array} search_results - An array of HashtagAutocompleteService::HashtagItem to sort
  #   @param {String} term - The search term which was used, which may help with sorting.
  #   @returns {Array} An Array of HashtagAutocompleteService::HashtagItem
  #   def self.search_sort(search_results, term)
  #   end
  #
  #   @param {Guardian} guardian - Current user's guardian, used for permission-based filtering
  #   @param {Integer} limit - The number of search results that should be returned by the query
  #   @returns {Array} An Array of HashtagAutocompleteService::HashtagItem
  #   def self.search_without_term(guardian, limit)
  #   end
  def register_hashtag_data_source(klass)
    DiscoursePluginRegistry.register_hashtag_autocomplete_data_source(klass, self)
  end

  def register_hashtag_content_store(klass)
    if !(klass < HashtagRemapper::Store)
      raise ArgumentError.new("Hashtag content stores must inherit from HashtagRemapper::Store")
    end

    DiscoursePluginRegistry.register_hashtag_content_store(klass, self)
  end

  ##
  # Used to set up the priority ordering of hashtag autocomplete results by
  # type using HashtagAutocompleteService.
  #
  # @param {String} type - Roughly corresponding to a model, can only be registered once
  #                        per context. The `category` and `tag` types are registered
  #                        for the `topic-composer` context by default in that priority order.
  # @param {String} context - The context in which the hashtag lookup or search is happening
  #                           in. For example, the Discourse composer context is `topic-composer`.
  #                           Different contexts may want to have different priority orderings
  #                           for certain types of hashtag result.
  # @param {Integer} priority - A number value for ordering type results when hashtag searches
  #                             or lookups occur. Priority is ordered by DESCENDING order.
  def register_hashtag_type_priority_for_context(type, context, priority)
    DiscoursePluginRegistry.register_hashtag_autocomplete_contextual_type_priority(
      { type: type, context: context, priority: priority },
      self,
    )
  end

  ##
  # Register a block that will be called when the UserDestroyer runs
  # with the :delete_posts opt set to true. It's important to note that the block will
  # execute before any other :delete_posts actions, it allows us to manipulate flags
  # before agreeing with them. For example, discourse-akismet makes use of this
  #
  # @param {Block} callback to be called with the user, guardian, and the destroyer opts as arguments
  def register_user_destroyer_on_content_deletion_callback(callback)
    DiscoursePluginRegistry.register_user_destroyer_on_content_deletion_callback(callback, self)
  end

  ##
  # Register a class that implements [BaseBookmarkable], which represents another
  # [ActiveRecord::Model] that may be bookmarked via the [Bookmark] model's
  # polymorphic association. The class handles create and destroy hooks, querying,
  # and reminders among other things.
  def register_bookmarkable(klass)
    return if Bookmark.registered_bookmarkable_from_type(klass.model.name).present?
    DiscoursePluginRegistry.register_bookmarkable(RegisteredBookmarkable.new(klass), self)
  end

  def register_notification_visibility_rule(types:, &rule)
    raise ArgumentError, "types cannot be empty" if types.blank?

    Notification.types.fetch_values(*types)
    DiscoursePluginRegistry.notification_visibility_rules << { plugin: self, types:, rule: }
  end

  ##
  # Register a class that implements [AdminDashboard::Reports::SourceProvider],
  # exposing a kind of report (built-in, Data Explorer query, etc.) for the
  # customisable Reports section on the new admin dashboard. The class must
  # inherit from AdminDashboard::Reports::SourceProvider and declare a unique
  # `.source_name`; see the base class for the full contract.
  def register_admin_dashboard_report_source(provider_class)
    if !provider_class.is_a?(Class) || !(provider_class < ::AdminDashboard::Reports::SourceProvider)
      raise ArgumentError,
            "register_admin_dashboard_report_source expects a subclass of " \
              "AdminDashboard::Reports::SourceProvider, got #{provider_class.inspect}"
    end

    existing =
      ::AdminDashboard::Reports::Registry.providers.find do |klass|
        klass.source_name.to_s == provider_class.source_name.to_s
      end

    return if existing == provider_class

    if existing
      raise ArgumentError,
            "Source #{provider_class.source_name.inspect} is already registered by #{existing}"
    end

    DiscoursePluginRegistry.register_admin_dashboard_report_source(provider_class, self)
  end

  ##
  # Register an object that inherits from [Summarization::Base], which provides a way
  # to summarize content. Staff can select which strategy to use
  # through the `summarization_strategy` setting.
  def register_summarization_strategy(strategy)
    Discourse.deprecate(
      "register_summarization_strategy is deprecated. Summarization code is now moved to Discourse AI",
    )
    if !strategy.class.ancestors.include?(Summarization::Base)
      raise ArgumentError.new("Not a valid summarization strategy")
    end
    DiscoursePluginRegistry.register_summarization_strategy(strategy, self)
  end

  ##
  # Register a block that will be called when PostActionCreator is going to notify a
  # user of a post action. If any of these handlers returns false the default PostCreator
  # call will be skipped.
  def register_post_action_notify_user_handler(handler)
    DiscoursePluginRegistry.register_post_action_notify_user_handler(handler, self)
  end

  # We strip posts before detecting mentions, oneboxes, attachments etc.
  # We strip those elements that shouldn't be detected. For example,
  # a mention inside a quote should be ignored, so we strip it off.
  # Using this API plugins can register their own post strippers.
  def register_post_stripper(&block)
    DiscoursePluginRegistry.register_post_stripper({ block: block }, self)
  end

  def register_search_group_query_callback(callback)
    DiscoursePluginRegistry.register_search_groups_set_query_callback(callback, self)
  end

  # Register a search index for a custom content type
  #
  # @param model_class [Class] The ActiveRecord model class
  # @param search_data_class [Class] The search data class (e.g., Chat::MessageSearchData)
  # @param index_version [Integer] The version number for this search index
  # @param search_data [Proc] Block that extracts search data from an object, receives (object, indexer_helper)
  #                          Should return hash with :a_weight, :b_weight, :c_weight, :d_weight keys
  # @param load_unindexed_record_ids [Proc] Block that loads record IDs needing reindexing, receives (limit:, index_version:)
  # @param enabled [Proc] Optional block that returns true/false to enable/disable the search index (default: -> { true })
  #
  # Example:
  #   register_search_index(
  #     enabled: -> { SiteSetting.chat_search_enabled },
  #     model_class: Chat::Message,
  #     search_data_class: Chat::MessageSearchData,
  #     index_version: 1,
  #     search_data: proc { |message, indexer_helper|
  #       {
  #         a_weight: message.message,
  #         d_weight: indexer_helper.scrub_html(message.cooked)[0..600_000]
  #       }
  #     },
  #     load_unindexed_record_ids: proc { |limit:, index_version:|
  #       Chat::Message
  #         .joins("LEFT JOIN chat_message_search_data ON chat_message_id = chat_messages.id")
  #         .where(
  #           "chat_message_search_data.locale IS NULL OR chat_message_search_data.locale != ? OR chat_message_search_data.version != ?",
  #           SiteSetting.default_locale,
  #           index_version,
  #         )
  #         .order("chat_messages.id ASC")
  #         .limit(limit)
  #         .pluck(:id)
  #     }
  #   )
  def register_search_index(
    model_class:,
    search_data_class:,
    index_version:,
    search_data:,
    load_unindexed_record_ids:,
    enabled: -> { true }
  )
    table_name = model_class.table_name.singularize

    handler = {
      table_name:,
      model_class:,
      search_data_class:,
      index_version:,
      search_data:,
      load_unindexed_record_ids: load_unindexed_record_ids,
      enabled:,
    }

    DiscoursePluginRegistry.register_search_handler(handler, self)
  end

  # Adds a custom rate limiter to the request rate limiters stack. Only one rate limiter is used per request and the
  # first rate limiter in the stack that is active is used. By default the rate limiters stack contains the following
  # rate limiters:
  #
  #   `RequestTracker::RateLimiters::User` - Rate limits authenticated requests based on the user's id
  #   `RequestTracker::RateLimiters::HealthCheck` - Rate limits health check requests per IP and backend hostname
  #   `RequestTracker::RateLimiters::IP` - Rate limits requests based on the IP address
  #
  # @param identifier [Symbol] A unique identifier for the rate limiter.
  #
  # @param key [Proc] A lambda/proc that defines the `rate_limit_key`.
  #   - Receives `request` (An instance of `Rack::Request`) as argument.
  #   - Should return a string representing the rate limit key.
  #
  # @param activate_when [Proc] A lambda/proc that defines when the rate limiter should be used for a request.
  #   - Receives `request` (An instance of `Rack::Request`) as argument.
  #   - Should return `true` if the rate limiter is active, otherwise `false`.
  #
  # @param global [Boolean] Whether the rate limiter applies globally across all sites. Defaults to `false`.
  #   - Ignored if `klass` is provided.
  #
  # @param after [Class, nil] The rate limiter class after which the new rate limiter should be added.
  #
  # @param before [Class, nil] The rate limiter class before which the new rate limiter should be added.
  #
  # @example Adding a rate limiter that rate limits all requests based on the country of the IP address
  #
  #   add_request_rate_limiter(
  #     identifier: :country,
  #     key: ->(request) { "country/#{DiscourseIpInfo.get(request.ip)[:country]}" },
  #     activate_when: ->(request) { DiscourseIpInfo.get(request.ip)[:country].present? },
  #   )
  def add_request_rate_limiter(
    identifier:,
    key:,
    activate_when:,
    global: false,
    after: nil,
    before: nil
  )
    raise ArgumentError, "only one of `after` or `before` can be provided" if after && before

    stack = Middleware::RequestTracker.rate_limiters_stack

    if (reference_klass = after || before) && !stack.include?(reference_klass)
      raise ArgumentError, "#{reference_klass} is not a valid value. Must be one of #{stack}"
    end

    klass =
      Class.new(RequestTracker::RateLimiters::Base) do
        define_method(:rate_limit_key) { key.call(@request) }
        define_method(:rate_limit_globally?) { global }
        define_method(:active?) { activate_when.call(@request) }
        define_method(:error_code_identifier) { identifier }
      end

    if after
      stack.insert_after(after, klass)
    elsif before
      stack.insert_before(before, klass)
    else
      stack.prepend(klass)
    end
  end

  # This method allows plugins to preload topic associations when loading topics
  # that make use of topic_list.
  #
  # @param fields [Symbol, Array<Symbol>, Hash] The topic associations to preload.
  #
  # @example
  #   register_topic_preloader_associations(:first_post)
  #   register_topic_preloader_associations([:first_post, :topic_embeds])
  #   register_topic_preloader_associations({ first_post: :uploads })
  #   register_topic_preloader_associations({ first_post: :uploads }) do
  #     SiteSetting.some_setting_enabled?
  #   end
  #
  # @return [void]
  def register_topic_preloader_associations(fields, &condition)
    DiscoursePluginRegistry.register_topic_preloader_association({ fields:, condition: }, self)
  end

  def about_json_metadata
    @about_json_metadata ||= JSON.parse(File.read("#{directory}/about.json"))
  rescue Errno::ENOENT
    nil
  end

  def test_required_plugins
    if urls = about_json_metadata&.dig("tests", "requiredPlugins")
      urls.map { |url| url.split("/").last.delete_suffix(".git") }
    end
  end

  protected

  def self.js_path
    File.expand_path "#{Rails.root.join("app/assets/generated")}"
  end

  def extra_js_file_path
    @extra_js_file_path ||=
      "#{Plugin::Instance.js_path}/#{directory_name}/plugins/#{directory_name}_extra.js"
  end

  def write_extra_js!
    contents = javascript_includes.map { |js| File.read(js) }

    if contents.present?
      ensure_directory(extra_js_file_path)
      Discourse::Utils.atomic_write_file(extra_js_file_path, contents.join("\n;\n"))
    else
      begin
        File.delete(extra_js_file_path)
      rescue Errno::ENOENT
      end
    end
  end

  def ensure_images_symlink!
    link_from = "#{Rails.root.join("app/assets/generated/#{directory_name}/images")}"
    link_target = "#{directory}/assets/images"

    if Dir.exist? link_target
      ensure_directory(link_from)
      Discourse::Utils.atomic_ln_s(link_target, link_from)
    else
      begin
        File.delete(link_from)
      rescue Errno::ENOENT
      end
    end
  end

  def register_assets!
    assets.each do |asset, opts, plugin_directory_name|
      DiscoursePluginRegistry.register_asset(asset, opts, plugin_directory_name)
    end
  end

  def register_service_workers!
    service_workers.each do |asset, opts|
      DiscoursePluginRegistry.register_service_worker(asset, opts)
    end
  end

  def register_locales!
    root_path = File.dirname(@path)

    locales.each do |locale, opts|
      opts = opts.dup
      opts[:client_locale_file] = Dir["#{root_path}/config/locales/client*.#{locale}.yml"].first ||
        ""
      opts[:server_locale_file] = Dir["#{root_path}/config/locales/server*.#{locale}.yml"].first ||
        ""

      locale_chain = opts[:fallbackLocale] ? [locale, opts[:fallbackLocale]] : [locale]
      lib_locale_path = File.join(root_path, "lib/javascripts/locale")

      path = File.join(lib_locale_path, "moment_js")
      opts[:moment_js] = find_locale_file(locale_chain, path)
      opts[:moment_js] = JsLocaleHelper.find_moment_locale(locale_chain) unless opts[:moment_js]

      path = File.join(lib_locale_path, "moment_js_timezones")
      opts[:moment_js_timezones] = find_locale_file(locale_chain, path)
      opts[:moment_js_timezones] = JsLocaleHelper.find_moment_locale(
        locale_chain,
        timezone_names: true,
      ) unless opts[:moment_js_timezones]

      if valid_locale?(opts)
        DiscoursePluginRegistry.register_locale(locale, opts)
      else
        msg = "Invalid locale! #{opts.inspect}"
        # The logger isn't always present during boot / parsing locales from plugins
        if Rails.logger.present?
          Rails.logger.error(msg)
        else
          puts msg
        end
      end
    end
  end

  def allow_new_queued_post_payload_attribute(attribute_name)
    reloadable_patch { NewPostManager.add_plugin_payload_attribute(attribute_name) }
  end

  ##
  # Allows plugins to preload topic associations when loading categories with topics.
  #
  # @param fields [Array<Symbol>] The topic associations to preload.
  #
  # @example Preload custom topic associations
  #
  #   register_category_list_topics_preloader_associations(%i[some_topic_association some_other_topic_association])
  #
  def register_category_list_topics_preloader_associations(associations)
    DiscoursePluginRegistry.register_category_list_topics_preloader_association(associations, self)
  end

  private

  def setting_category
    return if @enabled_site_setting.blank?
    SiteSetting.categories[enabled_site_setting]
  end

  def setting_category_name
    return if setting_category.blank? || setting_category == "plugins"
    I18n.t("admin_js.#{setting_category_label}")
  end

  def setting_category_label
    return if setting_category.blank? || setting_category == "plugins"
    "admin.site_settings.categories.#{setting_category}"
  end

  def validate_directory_column_name(column_name)
    match = /\A[_a-z]+\z/.match(column_name)
    unless match
      raise "Invalid directory column name '#{column_name}'. Can only contain a-z and underscores"
    end
  end

  def write_asset(path, contents)
    unless File.exist?(path)
      ensure_directory(path)
      File.open(path, "w") { |f| f.write(contents) }
    end
  end

  def valid_locale?(custom_locale)
    File.exist?(custom_locale[:client_locale_file]) &&
      File.exist?(custom_locale[:server_locale_file]) && custom_locale[:moment_js]
  end

  def find_locale_file(locale_chain, path)
    locale_chain.each do |locale|
      filename = File.join(path, "#{locale}.js")
      return locale, filename if File.exist?(filename)
    end
    nil
  end

  def register_permitted_bulk_action_parameter(name)
    DiscoursePluginRegistry.register_permitted_bulk_action_parameter(name, self)
  end

  def default_admin_route
    {
      label: setting_category_label || "#{name.underscore}.title",
      location: name,
      use_new_show_route: true,
      auto_generated: true,
    }
  end

  def pending_migration_error?(error)
    if error.is_a?(ActiveRecord::StatementInvalid)
      error.message.to_s.include?("PG::UndefinedTable")
    else
      # Raised by Rails when an enum's column has not been added yet
      error.message.to_s.start_with?("Undeclared attribute type for enum")
    end
  end
end
