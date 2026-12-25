# frozen_string_literal: true

require_relative "generic_bulk"

class BulkImport::GenericWithCache < BulkImport::Generic
  def self.cache_script
    root = ENV.fetch("MIGRATIONS_TOOLING_PATH") { Rails.root.join("plugins/migrations-tooling") }
    File.expand_path("scripts/content_cache/transfer.rb", root)
  end

  def initialize(db_path, uploads_db_path = nil, cache_path:)
    script = self.class.cache_script
    unless File.file?(script)
      raise ArgumentError,
            "Set MIGRATIONS_TOOLING_PATH to a checkout containing scripts/content_cache/transfer.rb"
    end
    require script
    @cache_path = cache_path
    @cache = BulkImport::ContentCache.new
    @cache.validate_import!(cache_path)
    super(db_path, uploads_db_path)
  end

  def run
    @cache.with_automatic_translation_disabled { super }
  end

  def load_imported_ids
    super
    capture_existing_sources if delta_import?
  end

  def import_site_settings
    # Keep core's settings logic and ROWID ordering. Only this connection
    # sees the filtered view, and the intermediate database stays intact.
    @source_db.execute(<<~SQL)
      CREATE TEMP VIEW site_settings AS
        SELECT ROWID AS ROWID, * FROM main.site_settings
        WHERE name <> 'ai_translation_enabled'
    SQL
    begin
      super
    ensure
      @source_db.execute("DROP VIEW temp.site_settings")
    end
  end

  def execute_after
    super
    invalidated = delta_import? ? invalidate_changed_sources(@delta_stats) : {}
    counts = @cache.import(@cache_path)
    puts "Content cache: #{invalidated.merge(counts).inspect}"
  end

  private

  def capture_existing_sources
    @post_sources = {}
    Post
      .where(id: PostLocalization.select(:post_id))
      .select(:id, :raw)
      .find_each { |post| @post_sources[post.id] = digest(post.raw) }
    @topic_sources = {}
    Topic
      .where(id: TopicLocalization.select(:topic_id))
      .includes(:first_post)
      .find_each { |topic| @topic_sources[topic.id] = topic_hash(topic) }
  end

  # Delta updates write directly to PostgreSQL without incrementing post versions.
  # Limit invalidation to records actually updated by this run.
  def invalidate_changed_sources(delta)
    counts = Hash.new(0)
    topic_ids = delta.fetch(:topics).fetch(:updated_ids).dup
    delta
      .fetch(:posts)
      .fetch(:updated_ids)
      .each_slice(1000) do |ids|
        Post
          .where(id: ids)
          .each do |post|
            topic_ids << post.topic_id if post.is_first_post?
            next unless @post_sources.key?(post.id) && @post_sources[post.id] != digest(post.raw)

            post.localizations.destroy_all
            post.update_column(:locale, nil)
            counts[:invalidated_posts] += 1
          end
      end

    topic_ids.each_slice(1000) do |ids|
      Topic
        .includes(:first_post)
        .where(id: ids)
        .each do |topic|
          next unless @topic_sources.key?(topic.id) && @topic_sources[topic.id] != topic_hash(topic)

          topic.localizations.destroy_all
          topic.update_column(:locale, nil)
          counts[:invalidated_topics] += 1
        end
    end
    counts
  end

  def digest(*values)
    Digest::SHA256.hexdigest(JSON.generate(values))
  end

  def topic_hash(topic)
    digest(topic.title, topic.excerpt, topic.first_post&.raw)
  end
end

if $PROGRAM_NAME == __FILE__
  usage = "Usage: CONTENT_CACHE=PATH bundle exec ruby #{__FILE__} INTERMEDIATE_DB [UPLOADS_DB]"
  if %w[-h --help].include?(ARGV.first)
    puts usage
    exit
  end

  cache_path = ENV["CONTENT_CACHE"].presence
  paths = ARGV.reject { |arg| arg == "bbcode-to-md" }
  unless cache_path && (1..2).cover?(paths.size) && paths.none? { |path| path.start_with?("-") }
    abort usage
  end
  BulkImport::GenericWithCache.new(*paths, cache_path:).start
end
