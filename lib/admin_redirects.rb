# frozen_string_literal: true

# Old admin URLs and where their pages live now, kept for a long time: docs,
# bookmarks and customers' own guides link to them. Core lists its URLs in
# config/admin_redirects.yml, each plugin in the `redirects` of its
# config/admin_features.yml.
#
# An entry has `from` (a path; a `:name` segment matches any one segment),
# `to` (a path, optionally with a query string; `:name` is replaced by the
# matched segment) and `note` (why the target is only a next-best match).
# The visited query string carries over and wins over `to`'s. `filter_words`
# names query params that become words of the target's `filter` instead
# (`dependsOn: "depends_on:"` turns `?dependsOn=x` into `filter=depends_on:x`).
# `settings: true` marks an old page of settings: with a `filter`, which names
# the setting a link is about and which feature tabs don't have, it opens All
# settings instead of `to`.
module AdminRedirects
  CORE_FILE = Rails.root.join("config/admin_redirects.yml")

  # Every entry, core first.
  def self.entries
    @entries ||= core_entries + plugin_entries
  end

  # Plugins' entries, each naming its plugin.
  def self.plugin_entries(plugins = Discourse.plugins_sorted_by_name(enabled_only: false))
    plugins.flat_map do |plugin|
      (plugin.admin_features[:redirects] || []).map do |entry|
        entry.deep_transform_keys(&:to_s).merge("plugin" => plugin.name)
      end
    end
  end

  def self.core_entries
    YAML.safe_load_file(CORE_FILE)["redirects"] || []
  end

  def self.reset!
    @entries = @exact = @patterns = nil
  end

  # The URL an old admin path (and its query string) now opens, if any.
  def self.target_for(path, query_string = nil)
    entry, params = entry_for(path)
    build(entry, params, query_string) if entry
  end

  def self.entry_for(path)
    path = normalize(path)
    return exact[path], {} if exact[path]
    match_pattern(path.split("/"))
  end

  def self.normalize(path)
    path = path.to_s
    path.length > 1 ? path.delete_suffix("/") : path
  end

  def self.exact
    @exact ||=
      entries
        .reject { _1["from"].include?(":") }
        .each_with_object({}) { |entry, exact| exact[normalize(entry["from"])] ||= entry }
  end

  def self.patterns
    @patterns ||=
      entries
        .select { _1["from"].include?(":") }
        .map { { entry: _1, segments: normalize(_1["from"]).split("/") } }
  end

  def self.match_pattern(segments)
    patterns.each do |pattern|
      params = match(pattern[:segments], segments)
      return pattern[:entry], params if params
    end
    nil
  end

  def self.match(pattern, segments)
    return if pattern.length != segments.length
    pairs = pattern.zip(segments)
    literal, named = pairs.partition { |expected, _| !expected.start_with?(":") }
    return if literal.any? { |expected, actual| expected != actual }
    return if named.any? { |_, actual| actual.blank? }
    named.to_h { |expected, actual| [expected.delete_prefix(":"), actual] }
  end

  def self.build(entry, params, query_string)
    visited = Rack::Utils.parse_query(query_string)
    if entry["settings"] && visited["filter"].present?
      return "#{ALL_SETTINGS}?#{Rack::Utils.build_query(filter: visited["filter"])}"
    end

    path, target_query = entry["to"].split("?", 2)
    path = path.split("/").map { |segment| substitute(segment, params) }.join("/")
    query = Rack::Utils.parse_query(target_query).transform_values { substitute(_1, params) }

    words =
      (entry["filter_words"] || {}).filter_map do |param, prefix|
        value = visited.delete(param.to_s)
        "#{prefix}#{value}" if value.present?
      end
    query.merge!(visited)
    query["filter"] = [*words, visited["filter"]].compact.join(" ") if words.any?

    query = query.reject { |_, value| value.blank? }
    query.empty? ? path : "#{path}?#{Rack::Utils.build_query(query)}"
  end

  def self.substitute(value, params)
    params.reduce(value) { |result, (name, actual)| result.gsub(":#{name}") { actual } }
  end

  ALL_SETTINGS = "/admin/all-settings"

  # Core feature tabs that show a page of their own in place (an embedded
  # list or an Overview), with the query params that page reads, which old
  # URLs may add. The app has them as admin-ia-forms' `embedsPage` forms and
  # the registry's `overview` tabs; a spec checks they match.
  PAGE_TABS = {
    "api-keys/api-keys" => [],
    "backups/backups" => [],
    "backups/logs" => [],
    "backups/overview" => [],
    "badges/badges" => [],
    "branding/color-palettes" => [],
    "branding/fonts" => [],
    "composer/form-templates" => [],
    "dashboard/highlights" => %w[end_date range start_date],
    "debug/debug" => [],
    "discussion/categories" => %w[type],
    "discussion/tags" => [],
    "discourse-id/settings" => [],
    "email-logs/bounced" => [],
    "email-logs/received" => [],
    "email-logs/rejected" => [],
    "email-logs/sent" => [],
    "email-logs/skipped" => [],
    "email-settings/advanced-test" => [],
    "email-settings/appearance" => %w[field],
    "email-settings/preview" => %w[email_type last_seen_at locale theme_id username],
    "email-settings/server" => [],
    "email-settings/templates" => [],
    "embed-on-your-site/crawlers" => [],
    "embed-on-your-site/hosts" => [],
    "embed-on-your-site/posts-and-topics" => [],
    "emoji-and-reactions/emoji" => [],
    "groups/all-groups" => %w[asc filter order type username],
    "interface-and-layout/welcome-banner" => [],
    "localization/site-texts" => %w[
      locale
      onlySelectedLocale
      outdated
      overridden
      q
      theme_id
      untranslated
    ],
    "logs-and-screening/screened-emails" => [],
    "logs-and-screening/screened-ips" => [],
    "logs-and-screening/screened-urls" => [],
    "logs-and-screening/search-logs" => %w[endDate period searchType startDate],
    "logs-and-screening/staff-actions" => %w[endDate filters startDate],
    "mcp-server/access" => [],
    "mcp-server/activity" => [],
    "mcp-server/authorizations" => [],
    "mcp-server/capabilities" => [],
    "mcp-server/oauth-clients" => [],
    "mcp-server/overview" => [],
    "moderation/flags" => [],
    "plugins/settings" => [],
    "problem-checks/checks" => [],
    "problem-checks/overview" => [],
    "problem-checks/problems" => [],
    "reports/reports" => [],
    "review/queue" => %w[
      additional_filters
      category_id
      claimed_by
      flagged_by
      from_date
      priority
      reviewed_by
      score_type
      sort_order
      status
      to_date
      topic_id
      type
      username
    ],
    "review/settings" => [],
    "setup-wizard/design-wizard" => [],
    "themes-and-components/components" => %w[filter status],
    "themes-and-components/theme-site-settings" => [],
    "themes-and-components/themes" => %w[repoName repoUrl],
    "tracking-and-seo/permalinks" => [],
    "tracking-and-seo/robots-txt" => [],
    "updates/upcoming-changes" => %w[changeNamesFilter enabled impactRole sort status type],
    "updates/what-s-new" => %w[scrollTo],
    "user-fields/user-fields" => [],
    "users/all-users" => %w[account_type activation asc filter list order username],
    "watched-words/block" => %w[filter],
    "watched-words/censor" => %w[filter],
    "watched-words/flag" => %w[filter],
    "watched-words/link" => %w[filter],
    "watched-words/replace" => %w[filter],
    "watched-words/require-approval" => %w[filter],
    "watched-words/silence" => %w[filter],
    "watched-words/tag" => %w[filter],
    "webhooks/settings" => [],
  }.freeze

  # The detail pages (new, edit) the app serves under feature tabs, as its
  # admin route map has them; a spec checks they match.
  DETAIL_PAGES = %w[
    /admin/features/community/composer/form-templates/new
    /admin/features/community/composer/form-templates/:id
    /admin/features/community/composer/form-templates/:id/translations
    /admin/features/members/user-fields/user-fields/new
    /admin/features/members/user-fields/user-fields/:id/edit
    /admin/features/site/tracking-and-seo/permalinks/new
    /admin/features/site/tracking-and-seo/permalinks/:permalink_id
    /admin/features/moderation/moderation/flags/new
    /admin/features/moderation/moderation/flags/:flag_id
    /admin/features/members/badges/badges/:badge_id
    /admin/features/members/badges/badges/:badge_id/award
    /admin/features/developers/api-keys/api-keys/new
    /admin/features/developers/api-keys/api-keys/:api_key_id
    /admin/features/developers/webhooks/settings/new
    /admin/features/developers/webhooks/settings/:web_hook_id
    /admin/features/developers/webhooks/settings/:web_hook_id/edit
    /admin/features/developers/embed-on-your-site/hosts/new
    /admin/features/developers/embed-on-your-site/hosts/:id
    /admin/features/community/emoji-and-reactions/emoji/new
    /admin/features/community/emoji-and-reactions/emoji/import
    /admin/features/site/email-settings/templates/:id
    /admin/features/appearance/branding/color-palettes/:palette_id
    /admin/features/site/localization/site-texts/:id
    /admin/features/members/users/all-users/bots/new
    /admin/features/members/users/all-users/:user_id/:username
    /admin/features/members/users/all-users/:user_id/:username/tl3_requirements
    /admin/features/members/users/all-users/:user_id/:username/badges
    /admin/features/developers/mcp-server/access/new
    /admin/features/developers/mcp-server/access/:group_id/edit
    /admin/features/developers/mcp-server/oauth-clients/new
    /admin/features/developers/mcp-server/oauth-clients/:id
    /admin/features/developers/mcp-server/oauth-clients/:id/edit
    /admin/features/analytics/reports/reports/:type
  ].freeze

  # Tabs that exist only while a setting is on (`requires_setting` in
  # config/admin_features.yml).
  TAB_SETTINGS =
    AdminFeatures.core[:features]
      .flat_map do |feature|
        (feature[:tabs] || []).filter_map do |tab|
          if tab[:requires_setting]
            ["#{feature[:item][:id]}/#{tab[:id]}", tab[:requires_setting].to_sym]
          end
        end
      end
      .to_h
      .freeze

  # The new page an old URL now opens, only while that page is the old page's
  # home: a feature tab that shows its settings or a page in place, a detail
  # page the app serves under such a tab, All settings for the site settings
  # pages and links to one setting, or a plugin's tab opening the page that
  # edits the settings of the plugin's settings page. Other feature tabs open
  # today's page, which a redirect would bounce straight back to; other detail
  # pages under tabs are not served yet, and a target whose query the tab
  # doesn't read (`?list=`) would lose the old page's filter. The admin search
  # page waits for its own replacement.
  def self.page_target_for(path, query_string = nil)
    entry, params = entry_for(path)
    return if !entry
    target = build(entry, params, query_string)
    target_path = target.split("?", 2).first
    if target_path == ALL_SETTINGS
      target if entry["settings"] || entry["from"].start_with?("/admin/site_settings")
    elsif renders_in_place?(target_path) && reads_query?(target_path, entry["to"])
      target
    elsif opens_plugin_settings_page?(entry["from"], target_path)
      target
    end
  end

  PLUGIN_SETTINGS_PAGE = %r{\A/admin/plugins/(?<plugin>[^/]+)/settings\z}

  # A plugin's settings page whose settings another of its pages edits (its
  # `settings_page` tab, like Automation's list) opens that tab, which opens
  # the page: a page other than the old one, so nothing bounces back.
  def self.opens_plugin_settings_page?(from, target_path)
    plugin = PLUGIN_SETTINGS_PAGE.match(normalize(from))&.[](:plugin)
    key = tab_key(target_path)
    return false if !plugin || !key
    tab = plugin_tabs.to_h[key]
    tab.present? && tab[:plugin] == plugin && tab[:settings_page].present? &&
      tab[:route].present? && tab[:route] != "adminPlugins.show.settings"
  end

  # A feature tab's path and what's below it. Feature ids are unique, so the
  # section segment isn't needed to find the tab.
  TAB_PATH = %r{\A(?<tab_path>/admin/features/[^/]+/(?<item>[^/]+)/(?<tab>[^/]+))(?<below>/.*)?\z}

  def self.tab_key(path)
    match = TAB_PATH.match(path)
    "#{match[:item]}/#{match[:tab]}" if match && !match[:below]
  end

  def self.renders_in_place?(path)
    return false if tab_path(path) != path && !detail_page?(path)
    key = tab_key(tab_path(path))
    return false if !key
    return false if TAB_SETTINGS[key] && !SiteSetting.public_send(TAB_SETTINGS[key])
    return true if PAGE_TABS.key?(key) || plugin_page_tabs.include?(key)
    SiteSetting.admin_tab_settings.key?(key) && !settings_page_tabs.include?(key)
  end

  def self.detail_page?(path)
    segments = path.split("/")
    DETAIL_PAGES.any? { match(_1.split("/"), segments) }
  end

  def self.reads_query?(path, to)
    added = Rack::Utils.parse_query(to.split("?", 2).second).keys
    (added - PAGE_TABS.fetch(tab_key(tab_path(path)), [])).empty?
  end

  # The feature tab a page lives under: the page's path to its tab segment.
  def self.tab_path(path)
    match = TAB_PATH.match(path)
    match ? match[:tab_path] : path
  end

  # Plugin tabs whose own page edits their settings, so they open it instead.
  def self.settings_page_tabs
    plugin_tabs.filter_map { |key, tab| key if tab[:settings_page] }
  end

  # Plugin tabs that show a page in place: their feature's Overview, the
  # card switching their upcoming change, or a tab standing in for today's
  # page (`replaces_page`).
  def self.plugin_page_tabs
    plugin_tabs.filter_map do |key, tab|
      key if tab[:overview] || tab[:upcoming_change] || tab[:replaces_page]
    end
  end

  def self.plugin_tabs
    Discourse
      .plugins_sorted_by_name(enabled_only: false)
      .flat_map do |plugin|
        features = plugin.admin_features
        tabs =
          (features[:tabs] || []).map { [_1[:item], _1[:tab]] } +
            (features[:features] || []).flat_map do |feature|
              (feature[:tabs] || []).map { [feature.dig(:item, :id), _1] }
            end
        tabs.filter_map { |item_id, tab| ["#{item_id}/#{tab[:id]}", tab] if tab }
      end
  end

  # Whether moderators have the feature tab a new page is on.
  def self.for_moderators?(target, user)
    key = tab_key(tab_path(target.split("?", 2).first))
    AdminFeatureData.as_json(user.guardian)["adminIa"]["features"].any? do |feature|
      feature["tabs"].any? { "#{feature["item"]["id"]}/#{_1["id"]}" == key }
    end
  end

  # Routes: with the new admin navigation on for them, staff loading an old
  # URL's page get a permanent redirect to its new home before the app boots;
  # moderators only when they have the tab it is on. JSON and XHR requests are
  # left alone, and so is everyone else.
  class Constraint
    def matches?(request)
      return false if !(request.get? || request.head?) || request.xhr? || !request.format.html?
      target = AdminRedirects.page_target_for(request.path_info)
      return false if target.blank? || !StaffConstraint.new.matches?(request)

      user = CurrentUser.lookup_from_env(request.env)
      return false if !UpcomingChanges.enabled_for_user?(:admin_new_navigation, user)
      AdminConstraint.new.matches?(request) ||
        (!user.admin? && AdminRedirects.for_moderators?(target, user))
    end
  end

  def self.call(env)
    request = ActionDispatch::Request.new(env)
    target = page_target_for(request.path_info, request.query_string)
    [301, { "Location" => "#{Discourse.base_path}#{target}", "Cache-Control" => "no-cache" }, []]
  end
end
