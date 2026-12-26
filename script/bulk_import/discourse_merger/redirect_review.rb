# frozen_string_literal: true

require_relative "support"
require_relative "redirect_rules"

module BulkImport::DiscourseMerge
  class RedirectReview
    LANDINGS = %w[/ /latest /top /categories /tags /groups /badges /users].freeze
    SECTION_NOTES = {
      "Homepage and section landings" => "Require an exact, approved old-host handoff entry.",
      "Profile and group activity" =>
        "Activity tabs, filters and member lists have no mapped object.",
      "Filtered lists and feeds" =>
        "Category and tag filters, searches, RSS and Atom have no mapped feed.",
      "Uploads and avatars" => "Media delivery follows the reviewed upload policy.",
      "Plugin routes" => "Review paths with the plugin owner. No generic forwarding.",
    }.freeze

    def self.build(plan, inventory, source_connection, configuration)
      new(plan, inventory, source_connection, configuration).build
    end

    def initialize(plan, inventory, source_connection, configuration)
      @plan = plan
      @source, @destination = inventory.values_at("source", "destination")
      @incoming = @source.fetch("content")
      @existing = @destination.fetch("content")
      @connection = source_connection
      @configuration = configuration
      @namespace = configuration.namespace
      @decisions = configuration.data.fetch("redirect_decisions", {})
      unless @decisions.is_a?(Hash) &&
               @decisions.all? { |key, value| key.is_a?(String) && value.is_a?(String) }
        raise Error, "redirect_decisions must map lookup keys to one of the choices in preview.md"
      end
      @used_decisions = Set.new
      @candidates = Hash.new { |hash, key| hash[key] = [] }
      @skipped = Hash.new(0)
      @legacy_exceptions = []
      @occupied_tag_ids = @incoming.fetch("tags").pluck("id").map(&:to_i).sort
      @collisions = []
      @blocked = []
      @existing_rules = SiteSetting.permalink_normalizations
      @stored = @existing.fetch("permalinks").index_by { |row| row.fetch("url") }
      @categories = plan.fetch("categories").index_by { |row| row.fetch("key") }
      @source_categories = @source.fetch("categories").index_by { |row| row.fetch("id").to_i }
      @site_private = @source.fetch("login_required") || @destination.fetch("login_required")
    end

    def build
      existing_entries = @existing_rules.split("|")
      generated = RedirectRules.entries(@namespace).uniq
      additions = generated - existing_entries
      @unrestricted_normalizer = Permalink::Normalizer.new((existing_entries + additions).join("|"))
      legacy = legacy_aliases
      protect_existing(additions, legacy)
      @normalizer = Permalink::Normalizer.new((existing_entries + additions).join("|"))
      topics_and_posts
      categories
      tags
      users
      groups
      badges
      published_pages
      rows = @candidates.keys.sort.filter_map { |key| review(key, @candidates.fetch(key)) }
      unknown = @decisions.keys - @used_decisions.to_a
      raise Error, "Stale or unknown redirect_decisions keys: #{unknown.join(", ")}" if unknown.any?

      {
        "existing_rules" => @existing_rules,
        "additions" => additions,
        "rows" => rows,
        "legacy_aliases" => legacy,
        "legacy_exceptions" => @legacy_exceptions,
        "occupied_tag_ids" => @occupied_tag_ids,
        "source_alias_collisions" => source_alias_collisions(rows, legacy),
        "landing_paths" => landing_paths,
        "skipped" => @skipped.sort.to_h,
        "collisions" => @collisions,
        "blocked" => @blocked,
        "public_media_forwarding" => !@site_private,
        "route_review" =>
          (
            if @site_private
              SECTION_NOTES.merge(
                "Uploads and avatars" =>
                  "One or both sites require login. Public media forwarding is withheld; arrange an access-controlled handoff.",
              )
            else
              SECTION_NOTES
            end
          ),
        "observed_path_roots" => observed_path_roots,
        "source_homepage" =>
          @incoming.fetch("source_settings").slice("default_homepage", "top_menu"),
      }
    end

    def self.preview(review)
      lines = ["", "## Old-host redirect review", ""]
      lines << "#{review.fetch("rows").size} approved native permalink rows. #{review.fetch("legacy_aliases").size} retained legacy aliases."
      review
        .fetch("rows")
        .group_by { |row| row.fetch("kind") }
        .each do |kind, rows|
          sample = rows.find { |row| !row["restricted"] } || rows.first
          lines << "- #{kind}: #{rows.size} lookup keys. Example: `#{sample.fetch("example")}` → `#{sample.fetch("key")}` → #{kind} from source #{sample.fetch("source_id")}."
        end
      existing = review.fetch("existing_rules").split("|")
      by_kind = review.fetch("rows").group_by { |row| row.fetch("kind") }
      posts = by_kind.fetch("post", [])
      tags = by_kind.fetch("tag", [])
      lines << "Old-host short links: #{posts.size} source post IDs map /p/ID to the corresponding topic/post-number permalink."
      lines << "Old-host tag lookups: #{tags.size} mapped tags. Slug/ID paths use the source ID. Bare numeric paths check the source ID first; other bare paths use the original tag name."
      occupied = review.fetch("occupied_tag_ids").to_set
      tags.each do |tag|
        name = tag.fetch("source_name")
        if name.match?(/\A\d+\z/) && occupied.include?(name.to_i) &&
             tag.fetch("source_id") != name.to_i
          lines << "- Old /tag/#{name} belongs to source tag ID #{name}; use the slug/ID URL for the numeric name of source tag #{tag.fetch("source_id")}."
        end
      end
      review
        .fetch("source_alias_collisions")
        .each do |collision|
          lines << "- Old-host collision at `#{collision.fetch("source_path")}` with `#{collision.fetch("canonical_key")}`: #{collision.fetch("resolution")}."
        end
      lines << "Existing destination normalization entries: #{existing.size}."
      lines.concat(existing.map { |entry| "- `#{entry}`" })
      lines << "Append #{review.fetch("additions").size} namespaced normalization entries after the existing setting."
      public_rows =
        review
          .fetch("rows")
          .select { |row| %w[group badge published_page].include?(row.fetch("kind")) }
      public_rows.each do |row|
        target =
          row["expected_path"] ||
            "badge #{row.fetch("badge_name")} (destination ID resolved on apply)"
        lines << "- Public link `#{row.fetch("example")}` → `#{target}`"
      end
      lines.concat(["", *review.fetch("additions").map { |rule| "- `#{rule}`" }, ""])
      review.fetch("skipped").each { |reason, count| lines << "- Skipped #{count}: #{reason}" }
      review.fetch("route_review").each { |section, note| lines << "- #{section}: #{note}" }
      lines << "- Source homepage settings: #{review.fetch("source_homepage").presence || "site defaults"}"
      lines << "- First path segments observed in internal topic links (counts): #{review.fetch("observed_path_roots")}"
      lines << "Set exact public landing paths in merge.yml under redirect_landings, for example {\"/\": \"/categories\"}. Approved: #{review.fetch("landing_paths")}."
      if review.fetch("collisions").any?
        lines << ""
        lines << "Set redirect_decisions in merge.yml using the listed key and one of its choices, then run plan again."
        review
          .fetch("collisions")
          .each do |entry|
            lines << "- `#{entry.fetch("key")}`: #{entry.fetch("reason")}. #{entry.fetch("decision")}. Choices: #{entry.fetch("choices").map { |value| "`#{value}`" }.join(", ")}."
          end
      end
      lines << "#{review.fetch("blocked").size} unresolved redirect conflicts."
      lines
    end

    private

    def add(path, kind, id, example: "/#{path}", **details)
      if path.match?(%r{(?:\.(?:rss|json|atom|xml|html|md)|/\.{1,2})\z}i)
        skip("Name conflicts with a feed, file format or reserved path")
        return
      end
      key = "#{@namespace}/#{path}"
      @candidates[key] << {
        "key" => key,
        "kind" => kind,
        "source_id" => id.to_i,
        "example" => example,
      }.merge(details.stringify_keys)
    end

    def source_slug(slug)
      Addressable::URI.normalize_component(slug, Addressable::URI::CharacterClasses::UNRESERVED)
    end

    def skip(reason)
      @skipped[reason] += 1
    end

    def topics_and_posts
      eligible = {}
      source_topics = @source.fetch("topics").index_by { |row| row.fetch("id").to_i }
      @plan
        .fetch("topics")
        .each do |row|
          id = row.fetch("source_topic_id")
          unless %w[copy_discussion keep_category_description].include?(row.fetch("action")) &&
                   row.fetch("source_archetype") == "regular" && !row["source_shared_draft"] &&
                   row.dig("source_state", "visible") && !row.dig("source_state", "deleted_at")
            skip("Excluded, private-message, draft, unlisted or deleted topic")
            next
          end
          slug = source_slug(source_topics.fetch(id).fetch("slug").to_s)
          # A numeric slug followed by an ID also spells a slugless reply.
          example = slug.blank? || slug.match?(/\A\d+\z/) ? "/t/#{id}" : "/t/#{slug}/#{id}"
          restricted = restricted?(row.fetch("source_category_id"), row.fetch("destination_key"))
          add("t/#{id}", "topic", id, example: example, restricted: restricted)
          eligible[id] = [example, restricted]
        end
      SourceRows.each(
        @connection,
        "SELECT id,topic_id,post_number,post_type,hidden,deleted_at FROM posts ORDER BY id",
      ) do |post|
        topic = post.fetch("topic_id").to_i
        unless eligible.key?(topic) && post.fetch("deleted_at").nil? &&
                 [false, "f"].include?(post.fetch("hidden")) &&
                 post.fetch("post_type").to_i == Post.types[:regular] &&
                 post.fetch("post_number").to_i.positive?
          skip("Post without a retained visible ordinary post target")
          next
        end
        number = post.fetch("post_number").to_i
        id = post.fetch("id").to_i
        example, restricted = eligible.fetch(topic)
        add(
          "t/#{topic}/#{number}",
          "post",
          id,
          example: "#{example}/#{number}",
          restricted: restricted,
        )
      end
    end

    def restricted?(source_category, key)
      @site_private || @source_categories.dig(source_category, "read_restricted") != "f" ||
        @categories.dig(key, "access") != "public"
    end

    def categories
      applied_tags = Set.new
      @plan
        .fetch("topics")
        .each do |topic|
          topic
            .fetch("add_tags")
            .each { |name| applied_tags << [topic.fetch("source_category_id"), name] }
        end
      @plan
        .fetch("source_category_actions")
        .each do |row|
          id, key = row.values_at("source_category_id", "destination_key")
          unless key
            skip("Excluded category")
            next
          end
          chain = []
          current = @source_categories.fetch(id)
          seen = Set.new
          while current && seen.add?(current.fetch("id"))
            chain.unshift(
              source_slug(current["slug"].presence || "#{current.fetch("id")}-category"),
            )
            current = @source_categories[current["parent_category_id"]&.to_i]
          end
          example = "/c/#{chain.join("/")}/#{id}"
          restricted = restricted?(id, key)
          if row["action"] == "topics_only" && row["tag"].present?
            if applied_tags.exclude?([id, row["tag"]]) || restricted || !SiteSetting.tagging_enabled
              skip("Dissolved category without a retained public tag landing")
              next
            end
            add(
              "c/#{id}",
              "category_tag",
              id,
              example: example,
              tag_name: row.fetch("tag"),
              restricted: false,
            )
          else
            add(
              "c/#{id}",
              "category",
              id,
              example: example,
              category_key: key,
              restricted: restricted,
            )
          end
        end
    end

    def tags
      enabled =
        @plan.dig("policy", "import_tags") && SiteSetting.tagging_enabled &&
          @incoming.dig("source_settings", "tagging_enabled") != "f"
      @incoming
        .fetch("tags")
        .each do |tag|
          unless enabled
            skip("Tags disabled on a site or by import policy")
            next
          end
          id = tag.fetch("id").to_i
          slug = source_slug(tag["slug"].presence || "#{id}-tag")
          add(
            "tag/#{id}",
            "tag",
            id,
            example: "/tag/#{slug}/#{id}",
            source_name: UrlHelper.encode_component(tag.fetch("name")),
          )
        end
    end

    def users
      mapped =
        @source.fetch("importable_user_ids").to_set +
          @source.fetch("canonical_account_matches").pluck("source_user_id") +
          @incoming.fetch("historical_users").map(&:to_i)
      @connection
        .exec("SELECT id,username FROM users ORDER BY id")
        .each do |row|
          if mapped.exclude?(row.fetch("id").to_i)
            skip("User without an importable or matched account")
            next
          end
          add("u/#{UrlHelper.encode_component(row.fetch("username"))}", "user", row.fetch("id"))
        end
    end

    def groups
      targets = @destination.fetch("groups").index_by { |row| row.fetch("id").to_i }
      automatic =
        targets
          .values
          .select { |group| group["automatic"] == "t" }
          .index_by { |group| group.fetch("name") }
      mappings = @plan.fetch("groups").index_by { |row| row.fetch("source_group_id") }
      @source
        .fetch("groups")
        .each do |group|
          id = group.fetch("id").to_i
          target =
            if group["automatic"] == "t"
              automatic[group.fetch("name")]
            elsif mappings.dig(id, "action") == "copy"
              group
            elsif mappings.dig(id, "action") == "reuse"
              targets.fetch(mappings.dig(id, "destination_group_id"))
            end
          unless !@site_private && group.fetch("visibility_level").to_i.zero? && target &&
                   target.fetch("visibility_level").to_i.zero?
            skip("Group excluded, unmapped or restricted")
            next
          end
          name = mappings.dig(id, "name") || target.fetch("name")
          add(
            "g/#{UrlHelper.encode_component(group.fetch("name"))}",
            "group",
            id,
            expected_path: "/g/#{name}",
          )
        end
    end

    def badges
      destination = @existing.fetch("badges").index_by { |row| row.fetch("name") }
      enabled =
        !@site_private && @incoming.dig("source_settings", "enable_badges") != "f" &&
          SiteSetting.enable_badges
      @incoming
        .fetch("badges")
        .each do |badge|
          target = destination.fetch(badge.fetch("name"), badge)
          unless enabled &&
                   [target, badge].all? { |row| row.values_at("enabled", "listable") == %w[t t] }
            skip("Badge disabled, unlisted or restricted")
            next
          end
          id = badge.fetch("id").to_i
          add(
            "badges/#{id}",
            "badge",
            id,
            example: "/badges/#{id}/#{Slug.for(badge.fetch("name"), "-")}",
            badge_name: target.fetch("name"),
          )
        end
    end

    def published_pages
      decisions = @plan.fetch("content").fetch("published_pages").index_by { |row| row.fetch("id") }
      topics = @plan.fetch("topics").index_by { |row| row.fetch("source_topic_id") }
      @incoming
        .fetch("published_pages")
        .each do |page|
          id = page.fetch("id").to_i
          decision = decisions.fetch(id)
          topic = topics.fetch(page.fetch("topic_id").to_i, {})
          public_source =
            !@source.fetch("login_required") ||
              @incoming.dig("source_settings", "show_published_pages_login_required") == "t"
          public_source &&=
            page["public"] == "t" ||
              @source_categories.dig(topic["source_category_id"], "read_restricted") == "f"
          public_target =
            @existing.dig("settings", "anonymous_publishing") &&
              (
                decision.dig("values", "public") ||
                  @categories.dig(topic["destination_key"], "access") == "public"
              )
          unless decision["action"] == "copied" && public_source && public_target
            skip("Published page omitted or restricted")
            next
          end
          add(
            "pub/#{page.fetch("slug")}",
            "published_page",
            id,
            expected_path: "/pub/#{page.fetch("slug")}",
          )
        end
    end

    def legacy_aliases
      source = @incoming.fetch("permalinks").index_by { |row| row.fetch("id").to_i }
      @plan
        .fetch("content")
        .fetch("permalinks")
        .filter_map do |decision|
          id = decision.fetch("id")
          path = source.fetch(id).fetch("url")
          source_path = "/#{path.delete_prefix("/")}"
          reason = decision["reason"] if decision["action"] == "skipped"
          key = UrlHelper.encode(Permalink.normalize_url(path)) unless reason
          reason ||= "Ambiguous path encoding" if !safe_alias_path?(source_path) ||
            (key && !safe_alias_path?("/#{key}"))
          reason ||= "Stored alias is changed by destination normalization" if key &&
            Permalink.normalize_url(key) != key
          if reason
            skip("Legacy alias: #{reason}")
            @legacy_exceptions << {
              "source_id" => id,
              "source_path" => source_path,
              "reason" => reason,
            }
            next
          end
          {
            "source_id" => id,
            "source_path" => source_path,
            "key" => key,
            "action" => decision.fetch("action"),
          }
        end
    end

    def safe_alias_path?(path)
      decoded = URI::DEFAULT_PARSER.unescape(path)
      decoded.valid_encoding? && !path.include?("#") && !path.match?(/%2f/i) &&
        !decoded.start_with?("//") && !decoded.match?(/[[:cntrl:]\\]/) &&
        !decoded.split("?", 2).first.split("/").intersect?(%w[. ..])
    end

    def source_alias_collisions(rows, retained)
      aliases = retained + @legacy_exceptions
      return [] if aliases.empty?
      by_key = rows.index_by { |row| row.fetch("key") }
      posts =
        rows.select { |row| row.fetch("kind") == "post" }.index_by { |row| row.fetch("source_id") }
      tags =
        rows.select { |row| row.fetch("kind") == "tag" }.index_by { |row| row.fetch("source_name") }
      occupied = @occupied_tag_ids.to_set
      source_rules = Permalink::Normalizer.new(RedirectRules.entries(@namespace).join("|"))
      aliases.filter_map do |entry|
        path = entry.fetch("source_path")
        next unless safe_alias_path?(path)
        row =
          case path
          when %r{\A/p/(\d+)(?:/\d+)?/?(?:\?u=[%[:alnum:]_.-]+)?\z}
            posts[Regexp.last_match(1).to_i]
          when %r{\A/tag/([^/?#]+)/?\z}
            name = Regexp.last_match(1)
            next if name.match?(/\.(?:rss|json|atom|xml|html|md)\z/i)
            if name.match?(/\A\d+\z/) && occupied.include?(name.to_i)
              by_key["#{@namespace}/tag/#{name.to_i}"]
            else
              tags[name]
            end
          else
            by_key[source_rules.normalize("#{@namespace}#{path}")]
          end
        next unless row
        resolution =
          if entry["action"]
            "Keep the reviewed exact legacy alias (#{entry.fetch("action")})"
          else
            "Use the native mapping; source alias omitted by the legacy alias policy"
          end
        {
          "source_id" => entry.fetch("source_id"),
          "source_path" => path,
          "canonical_key" => row.fetch("key"),
          "resolution" => resolution,
        }
      end
    end

    # An appended rule can make an existing literal permalink unreachable.
    # Withhold the entire offending rule, even when the operator keeps that URL.
    def protect_existing(additions, legacy)
      original = Permalink::Normalizer.new(@existing_rules)
      keys = (@stored.keys + legacy.pluck("key")).uniq.sort
      additions.reject! do |rule|
        normalizer = Permalink::Normalizer.new(rule)
        shadowed =
          keys.select do |key|
            current = original.normalize(key)
            normalizer.normalize(current) != current
          end
        shadowed.each do |key|
          conflict(
            key,
            "Generated normalization would change an existing permalink; the rule is withheld",
            ["keep_destination"],
          )
        end
        shadowed.any?
      end
    end

    def conflict(key, reason, choices, default: nil)
      decision = @decisions[key]
      if decision && !choices.include?(decision)
        raise Error, "Invalid redirect_decisions choice for #{key}; choose #{choices.join(", ")}"
      end
      @used_decisions.add(key) if decision
      entry = {
        "key" => key,
        "reason" => reason,
        "choices" => choices,
        "decision" => decision || default || "Review required",
      }
      @collisions << entry
      @blocked << entry unless decision || default
      decision || default
    end

    def review(key, candidates)
      if @stored.key?(key) || native_route?(key)
        conflict(
          key,
          "Destination already owns this lookup path",
          %w[keep_destination skip],
          default: "keep_destination",
        )
        return
      end
      reachable =
        candidates.all? do |row|
          example = "#{@namespace}#{row.fetch("example")}"
          probes = lookup_examples(key, example)
          if probes.any? { |path| @normalizer.normalize(path) != key }
            shadow = probes.find { |path| @unrestricted_normalizer.normalize(path) != key }
            if shadow
              conflict(
                key,
                "An earlier normalization shadows /#{shadow}",
                %w[skip keep_destination],
              )
            else
              skip("Variant depends on a withheld normalization rule")
            end
            next false
          end
          if example != key && native_route?(example)
            skip("Variant conflicts with a live destination route")
            next false
          end
          true
        end
      return unless reachable
      targets = candidates.index_by { |row| "#{row.fetch("kind")}:#{row.fetch("source_id")}" }
      return targets.values.first if targets.size == 1 && !@decisions.key?(key)
      choices = ["skip", *targets.keys.sort]
      decision =
        conflict(key, "Incoming lookup candidates: #{targets.keys.sort.join(", ")}", choices)
      targets[decision]
    end

    def lookup_examples(key, example)
      return key, example if @existing_rules.empty?
      paths = [key, example, "#{key}/", "#{example}/"]
      suffix = key.delete_prefix("#{@namespace}/")
      case suffix
      when %r{\At/}
        paths << "#{@namespace}/t/stale-topic-name/#{suffix.delete_prefix("t/")}"
        paths << "#{example}?u=member"
      when %r{\Au/}
        paths << "#{@namespace}/users/#{suffix.delete_prefix("u/")}"
      when %r{\Ag/}
        paths << "#{@namespace}/groups/#{suffix.delete_prefix("g/")}"
      end
      paths.uniq
    end

    # Evaluate the route constraints and engine mounts without dispatching a GET
    # or running the final PermalinkConstraint database lookup for every post.
    def native_route?(key)
      origin = @configuration.data.fetch("destination_url")
      request = ActionDispatch::Request.new(Rack::MockRequest.env_for("#{origin}/#{key}"))
      live_endpoint?(Rails.application.routes, request)
    end

    def live_endpoint?(routes, request)
      routes
        .router
        .recognize(request) do |route, params|
          next if params[:controller] == "permalinks" && params[:action] == "show"
          request.path_parameters = params
          endpoint = route.app
          next unless endpoint.matches?(request)
          return true unless endpoint.engine?
          return true if live_endpoint?(endpoint.rack_app.routes, request)
        end
      false
    end

    def landing_paths
      configured = @configuration.data.fetch("redirect_landings", {})
      unless configured.is_a?(Hash)
        raise Error, "redirect_landings must be a mapping of exact public paths"
      end
      supported = %w[/ /categories /latest /top]
      supported << "/badges" if SiteSetting.enable_badges
      supported << "/tags" if SiteSetting.tagging_enabled
      supported << "/groups" if SiteSetting.enable_group_directory
      supported << "/users" if SiteSetting.enable_user_directory
      configured.each do |path, target|
        if @site_private || LANDINGS.exclude?(path) || supported.exclude?(target)
          raise Error,
                "Invalid or private redirect_landings entry #{path.inspect} => #{target.inspect}; choose a public source landing and destination section"
        end
      end
      configured.sort.to_h
    end

    def observed_path_roots
      # Count first segments only. Queries, fragments and private deep paths stay
      # out of the artifact. Unrecognized roots are evidence for operator review.
      hostname = URI.parse(@configuration.data.fetch("source_url")).host
      @connection
        .exec_params(<<~SQL, [hostname])
        SELECT root, count(*) AS n FROM (
          SELECT substring(regexp_replace(url, '^https?://[^/]+', '', 'i') FROM '^/([a-zA-Z0-9_-]+)(?:[/?.#]|$)') AS root
          FROM topic_links WHERE internal AND lower(domain)=lower($1)
        ) paths WHERE root IS NOT NULL GROUP BY root ORDER BY root
      SQL
        .to_h { |row| [row.fetch("root"), row.fetch("n").to_i] }
    end
  end
end
