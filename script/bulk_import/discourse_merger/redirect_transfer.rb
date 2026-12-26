# frozen_string_literal: true

require_relative "support"

module BulkImport::DiscourseMerge
  # Resolve reviewed source identities only after the importer has assigned destination IDs.
  # Verification performs the same resolution independently using the frozen ledger.
  class RedirectTransfer
    NATIVE = %w[topic post category tag user].freeze
    TARGETS = (NATIVE.map { |type| "#{type}_id" } + ["external_url"]).freeze

    def initialize(plan, maps, category_keys, content_ids)
      @policy = plan.fetch("policy")
      @review = plan.fetch("redirects")
      @maps, @categories, @content_ids = maps, category_keys, content_ids
      @namespace = @policy.fetch("namespace")
    end

    def resolved_rows
      @review
        .fetch("rows")
        .map do |row|
          id = row.fetch("source_id")
          kind = row.fetch("kind")
          target =
            case kind
            when "category"
              { "category_id" => @categories.fetch(row.fetch("category_key")) }
            when "category_tag"
              { "tag_id" => Tag.where_name(row.fetch("tag_name")).first!.id }
            when "topic", "post", "tag", "user"
              { "#{kind}_id" => @maps.fetch(kind.pluralize.to_sym).fetch(id) }
            else
              { "external_url" => public_path(kind, id) }
            end
          raise Error, "Unmapped redirect #{row.fetch("key")}" if target.values.first.blank?
          if row["expected_path"] && row["expected_path"] != target["external_url"]
            raise Error,
                  "Final redirect path differs from the reviewed path for #{row.fetch("key")}"
          end
          row.merge(target)
        end
    end

    def public_path(kind, id)
      case kind
      when "group"
        group = Group.find(@maps.fetch(:groups).fetch(id))
        if !SiteSetting.login_required && Guardian.new.can_see_group?(group)
          return "/g/#{group.name}"
        end
      when "badge"
        badge = Badge.find(@maps.fetch(:badges).fetch(id))
        if !SiteSetting.login_required && SiteSetting.enable_badges && badge.enabled &&
             badge.listable
          return "/badges/#{badge.id}/#{badge.slug}"
        end
      when "published_page"
        page = PublishedPage.find(@content_ids.fetch("published_pages").fetch(id))
        if SiteSetting.enable_page_publishing && !SiteSetting.secure_uploads &&
             (!SiteSetting.login_required || SiteSetting.show_published_pages_login_required) &&
             (page.public || Guardian.new.can_see_topic?(page.topic))
          return page.path
        end
      end
      raise Error, "Redirect target #{kind} #{id} is unavailable to anonymous visitors"
    end

    def settings
      [@review.fetch("existing_rules"), *@review.fetch("additions")].reject(&:empty?).join("|")
    end

    def install!
      raise Error, "Unresolved redirect decisions" if @review.fetch("blocked").any?
      rows = resolved_rows
      Permalink.transaction do
        Permalink.connection.execute("LOCK TABLE permalinks IN SHARE ROW EXCLUSIVE MODE")
        unless SiteSetting.permalink_normalizations == @review.fetch("existing_rules")
          raise Error, "Permalink normalizations changed after plan review"
        end
        rows.each_slice(1000) do |batch|
          existing = Permalink.where(url: batch.pluck("key")).index_by(&:url)
          inserts =
            batch.filter_map do |row|
              key = row.fetch("key")
              attrs = row.slice(*TARGETS)
              if (stored = existing[key])
                unless attrs == stored.attributes.slice(*TARGETS).compact
                  raise Error, "Redirect collision at #{key}"
                end
                next
              end
              TARGETS.index_with { |field| attrs[field] }.merge("url" => key)
            end
          Permalink.insert_all!(inserts) if inserts.any?
        end
        SiteSetting.permalink_normalizations = settings if @review.fetch("additions").any?
      end
      rows
    end

    def verify_rows!(rows)
      unless SiteSetting.permalink_normalizations == settings
        raise Error, "Installed permalink normalizations changed"
      end
      unless resolved_rows == rows
        raise Error, "Redirect destinations differ from the import ledger"
      end
      rows.each_slice(1000) do |batch|
        records = Permalink.where(url: batch.pluck("key")).index_by(&:url)
        batch
          .group_by { |r| NATIVE.find { |type| r.key?("#{type}_id") } }
          .each do |type, group|
            next unless type
            ids = group.pluck("#{type}_id").uniq
            unless type.classify.constantize.where(id: ids).count == ids.size
              raise Error, "A mapped #{type} permalink target is missing"
            end
          end
        batch.each do |row|
          key = row.fetch("key")
          example = row.fetch("example", "/#{key.delete_prefix("#{@namespace}/")}")
          normalized = Permalink.normalize_url("/#{@namespace}#{example}")
          actual = records[key]&.attributes&.slice(*TARGETS)&.compact
          unless normalized == key && Permalink.normalize_url("/#{key}") == key &&
                   actual == row.slice(*TARGETS)
            raise Error, "Redirect lookup or target changed at #{key}"
          end
        end
      end
      rows
        .group_by { |row| [row["kind"], row["restricted"], row["key"].split("/")[1]] }
        .each_value do |group|
          row = group.first
          key = row.fetch("key")
          original = row.fetch("example", "/#{key.delete_prefix("#{@namespace}/")}")
          target = Permalink.find_by_url("/#{@namespace}#{original}")
          unless target && target.url == key && target.target_url.present?
            raise Error, "Cannot resolve reviewed source URL #{original} via #{key}"
          end
          if row["restricted"]
            category = target.category || target.topic&.category || target.post&.topic&.category
            if category&.read_restricted? && Guardian.new.can_see_permalink_target?(target)
              raise Error, "Anonymous visitors can follow the restricted permalink #{key}"
            end
          end
        end
      true
    end

    def manifest(rows, source, media_urls)
      aliases = @review.fetch("legacy_aliases")
      alias_ids = @content_ids.fetch("permalinks", {})
      paths = Permalink.where(id: alias_ids.values).pluck(:id, :url).to_h
      {
        "version" => 2,
        "namespace" => @namespace,
        "source_host" => @policy.fetch("source_host"),
        "destination_host" => @policy.fetch("destination_host"),
        "topics" =>
          rows
            .select { |r| r["kind"] == "topic" }
            .to_h { |r| [r["source_id"].to_s, r.fetch("topic_id")] },
        "rows" => rows,
        "media" => public_media(source, media_urls),
        "legacy_aliases" =>
          aliases.map { |r| r.merge("url" => paths.fetch(alias_ids.fetch(r.fetch("source_id")))) },
        "review" => @review.except("rows", "legacy_aliases"),
      }
    end

    def public_media(source, media_urls)
      return {} unless @review.fetch("public_media_forwarding")
      # Read the effective visibility at both ends; a matching SHA-1 alone does
      # not make a secure upload suitable for a public host redirect.
      result = {}
      sql = <<~SQL
        SELECT u.id AS original_id, u.url, u.id, 'uploads' AS kind
        FROM uploads u WHERE u.id > 0 AND NOT u.secure AND u.access_control_post_id IS NULL
        UNION ALL
        SELECT u.id, i.url, i.id, 'optimized_images' FROM optimized_images i
        JOIN uploads u ON u.id = i.upload_id
        WHERE u.id > 0 AND NOT u.secure AND u.access_control_post_id IS NULL
      SQL
      SourceRows.each_batch(source, sql) do |batch|
        targets = batch.filter_map { |r| @maps.fetch(:uploads)[r["original_id"].to_i] }
        public_uploads =
          Upload
            .where(id: targets, secure: false, access_control_post_id: nil)
            .pluck(:id, :url)
            .to_h
        image_ids =
          batch.filter_map do |r|
            if r.fetch("kind") == "optimized_images"
              @maps.fetch(:optimized_images)[r.fetch("id").to_i]
            end
          end
        image_paths =
          OptimizedImage.where(id: image_ids, upload_id: public_uploads.keys).pluck(:id, :url).to_h
        batch.each do |r|
          dest_id = @maps.fetch(:uploads)[r["original_id"].to_i]
          next unless public_uploads.key?(dest_id)
          old = r.fetch("url")
          url = media_urls[old]
          url ||=
            if r.fetch("kind") == "uploads"
              public_uploads.fetch(dest_id)
            else
              image_paths[@maps.fetch(:optimized_images)[r.fetch("id").to_i]]
            end
          next if url.blank? || url.start_with?("#")
          result[old] = url
        end
      end
      result
    end
  end
end
