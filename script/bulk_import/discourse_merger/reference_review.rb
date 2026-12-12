# frozen_string_literal: true

require_relative "support"

module BulkImport::DiscourseMerge
  # Use the same snapshot and topic selection as apply. Findings bind each exception
  # to the contents of a single post or revision.
  class ReferenceReview
    def initialize(plan, inventory)
      @plan = plan
      source, destination = inventory.values_at("source", "destination")
      @hashes =
        [source, destination].flat_map { |site| site.fetch("uploads").pluck("sha1") }.compact.to_set
      @upload_ids = source.fetch("uploads").pluck("id").map(&:to_i).to_set
      @avatar_users =
        plan
          .fetch("matched_avatars", [])
          .flat_map { |d| d.fetch("sources").values }
          .map(&:downcase)
          .to_set
      @paths =
        %w[uploads optimized_images]
          .flat_map { |table| source.fetch(table).map { |row| URI.parse(row.fetch("url")).path } }
          .to_set
      @host = plan.fetch("policy").fetch("source_host")
      hosts = Regexp.union([@host, plan.fetch("policy").fetch("destination_host")].uniq)
      @native_token =
        %r{(?<![\w/.:])(?:upload://|(?:(?:https?:)?//(?:#{hosts}))?/uploads/short-url/)([A-Za-z0-9]+)}
      @urls =
        %r{(?<![\w/.:])(?:upload://[A-Za-z0-9][\w.-]*|(?:(?:https?:)?//(?:#{hosts}))?/(?:uploads/(?:short-url/[\w.-]+|[\w.-]+/(?:original|optimized)/\d+X/[\w./%-]+)|user_avatar/[\w.%/-]+/\d+/\d+(?:_\d+)?\.png))(?![\w./%?#&=~+\-])}
    end

    def missing?(url)
      if (token = url[%r{(?:upload://|/short-url/)([a-zA-Z0-9]+)}, 1])
        return !@hashes.include?(Upload.sha1_from_base62_encoded(token))
      end
      path = URI.parse(url).path
      if (avatar = path.match(%r{\A/user_avatar/([^/]+)/([^/]+)/\d+/(\d+)(?:_\d+)?\.png\z}))
        return(
          avatar[1] == @host &&
            !@avatar_users.include?(URI::DEFAULT_PARSER.unescape(avatar[2]).downcase) &&
            !@upload_ids.include?(avatar[3].to_i)
        )
      end
      return false if @paths.include?(path)
      root = @plan.dig("upload_policy", "source_upload_root")
      relative = path[%r{/uploads/[^/]+/((?:original|optimized)/.*)\z}, 1]
      sha = File.basename(path)[/\A([0-9a-f]{40})[._]/, 1]
      if !root || !relative || @hashes.include?(sha) ||
           Artifacts.upload_path(root, relative, existing: false).exist?
        raise Error, "Resolve source media path before apply: #{url}"
      end
      true
    end

    def urls(text, cooked: false, reviewed: nil)
      text = text.to_s
      text = text.gsub(reviewed, "") if reviewed
      parts = References.content_segments(text, cooked)
      parts
        .each_slice(2)
        .flat_map do |part, _code|
          missing = part.scan(@urls).select { |url| missing?(url) }
          remaining =
            missing.empty? ? part : part.gsub(ReviewedRevisionUploads.pattern(missing), "")
          remaining.scan(@native_token) do |tokens|
            if @hashes.exclude?(Upload.sha1_from_base62_encoded(tokens.first))
              raise Error,
                    "Inspect unsupported native media reference before apply: #{Regexp.last_match[0]}"
            end
          end
          missing
        end
        .uniq
        .sort
    end

    def strings(value, &block)
      case value
      when Hash
        value.each_value { |item| strings(item, &block) }
      when Array
        value.each { |item| strings(item, &block) }
      when String
        yield value
      end
    end

    def scan(connection)
      selection = Selection.new(Plan.new(@plan))
      posts = @plan.fetch("preserved_broken_post_uploads", []).dup
      post_patterns =
        posts
          .group_by { |p| p.fetch("source_post_id") }
          .transform_values { |entries| ReviewedRevisionUploads.pattern(entries.pluck("url")) }
      revisions =
        @plan
          .fetch("preserved_broken_revision_uploads", [])
          .index_by { |r| r["source_revision_id"] }
      SourceRows.each(
        connection,
        "SELECT id, topic_id, raw, cooked FROM posts WHERE #{selection.topic_test("topic_id")} ORDER BY id",
      ) do |row|
        reviewed = post_patterns[row["id"].to_i]
        found =
          urls(row["raw"], reviewed: reviewed) |
            urls(row["cooked"], cooked: true, reviewed: reviewed)
        found.each do |url|
          posts << {
            "source_post_id" => row["id"].to_i,
            "source_topic_id" => row["topic_id"].to_i,
            "url" => url,
            "raw_sha256" => Digest::SHA256.hexdigest(row["raw"].to_s),
            "cooked_sha256" => Digest::SHA256.hexdigest(row["cooked"].to_s),
          }
        end
      end
      sql =
        "SELECT r.id,r.post_id,p.topic_id,r.modifications FROM post_revisions r JOIN posts p ON p.id=r.post_id WHERE #{selection.topic_test("p.topic_id")} ORDER BY r.id"
      SourceRows.each(connection, sql) do |row|
        data = row["modifications"]
        next unless data && data.match?(%r{upload://|/uploads/|/user_avatar/})
        found = []
        id = row["id"].to_i
        approved =
          revisions[id] && ReviewedRevisionUploads.pattern(revisions.fetch(id).fetch("urls"))
        strings(PostRevision.type_for_attribute("modifications").deserialize(data)) do |text|
          found.concat(urls(text, reviewed: approved))
        end
        next if found.empty?
        revisions[id] = {
          "source_revision_id" => id,
          "source_post_id" => row["post_id"].to_i,
          "source_topic_id" => row["topic_id"].to_i,
          "modifications_sha256" => Digest::SHA256.hexdigest(data),
          "urls" => (found + Array(revisions.dig(id, "urls"))).uniq.sort,
        }
      end
      @plan["preserved_broken_post_uploads"] = posts.uniq.sort_by do |r|
        r.values_at("source_post_id", "url")
      end if posts.any?
      @plan["preserved_broken_revision_uploads"] = revisions.sort.map(&:last) if revisions.any?
    end
  end
end
