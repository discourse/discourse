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
# `admin_only: true` keeps an entry from moderators when its target is an
# admin-only page: they open the old URL as before (the app sends them Home).
module AdminRedirects
  CORE_FILE = Rails.root.join("config/admin_redirects.yml")
  ALL_SETTINGS = "/admin/all-settings"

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

  # The entry an old admin path matches, with its named segments.
  def self.entry_for(path)
    path = normalize(path)
    exact[path] ? [exact[path], {}] : match_pattern(path.split("/"))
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

  # Routes: answer HTML page loads by staff for an old URL with a permanent
  # redirect, before the app boots. JSON and XHR requests are left alone, and
  # anyone else sees what they saw before (not found).
  class Constraint
    def matches?(request)
      return false if !(request.get? || request.head?) || request.xhr? || !request.format.html?
      entry, _ = AdminRedirects.entry_for(request.path_info)
      return false if !entry
      (entry["admin_only"] ? AdminConstraint : StaffConstraint).new.matches?(request)
    end
  end

  def self.call(env)
    request = ActionDispatch::Request.new(env)
    target = target_for(request.path_info, request.query_string)
    [301, { "Location" => "#{Discourse.base_path}#{target}", "Cache-Control" => "no-cache" }, []]
  end
end
