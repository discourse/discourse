# frozen_string_literal: true

generic_import_available =
  begin
    require "sqlite3"
    require "redcarpet"
    true
  rescue LoadError
    false
  end

if generic_import_available
  require_relative "../../../script/bulk_import/generic_bulk_with_cache"

  RSpec.describe BulkImport::GenericWithCache do
    around do |example|
      Dir.mktmpdir do |dir|
        @cache_path = File.join(dir, "cache.db")
        @source_path = File.join(dir, "source.db")
        SQLite3::Database.open(@source_path) { |db| db.execute_batch(<<~SQL) }
            CREATE TABLE categories (id INTEGER, about_topic_title TEXT, existing_id INTEGER);
            CREATE TABLE users (id INTEGER);
            CREATE TABLE topics (id INTEGER);
            CREATE TABLE posts (id INTEGER);
            CREATE TABLE site_settings (name TEXT, value TEXT, action TEXT);
            INSERT INTO site_settings VALUES ('title', 'First title', 'update');
            INSERT INTO site_settings VALUES ('ai_translation_enabled', 'true', 'update');
            INSERT INTO site_settings VALUES ('title', 'Last title', 'update');
          SQL
        example.run
      end
    end

    it "explains how to locate the external script when the tooling is unavailable" do
      previous = ENV["MIGRATIONS_TOOLING_PATH"]
      ENV["MIGRATIONS_TOOLING_PATH"] = File.dirname(@source_path)
      expect { described_class.new(@source_path, cache_path: @cache_path) }.to raise_error(
        ArgumentError,
        /MIGRATIONS_TOOLING_PATH/,
      )
    ensure
      ENV["MIGRATIONS_TOOLING_PATH"] = previous
    end

    context "with the transfer scripts available" do
      before do
        skip "Requires the content transfer scripts" unless File.file?(described_class.cache_script)
        require described_class.cache_script
      end

      it "rejects a missing cache before the bulk import starts" do
        expect { described_class.new(@source_path, cache_path: @cache_path) }.to raise_error(
          ArgumentError,
          /Content cache not found/,
        )
      end

      it "keeps the normal settings order and restores automatic translation on import failure" do
        unless SiteSetting.respond_to?(:ai_translation_enabled)
          skip "Requires automatic translation settings"
        end
        SiteSetting.provider.save(:ai_translation_enabled, "t", SiteSetting.types[:bool])
        SiteSetting.refresh!
        BulkImport::ContentCache.new.export(@cache_path)
        importer_class =
          Class.new(described_class) do
            attr_reader :translation_enabled

            # Core warms up a missing translation key, which raises in specs.
            def preload_i18n
            end

            def preflight
              import_site_settings
              @translation_enabled = SiteSetting.ai_translation_enabled
              raise "interrupted"
            end
          end

        importer = importer_class.new(@source_path, cache_path: @cache_path)
        previous_level = Rails.logger.level
        begin
          expect { importer.run }.to raise_error("interrupted")
        ensure
          Rails.logger.level = previous_level
        end

        expect(SiteSetting.title).to eq("Last title")
        expect(importer.translation_enabled).to be(false)
        expect(SiteSetting.ai_translation_enabled).to be(true)
        SQLite3::Database.open(@source_path, readonly: true) do |db|
          expect(
            db.get_first_value(
              "SELECT value FROM site_settings WHERE name = 'ai_translation_enabled'",
            ),
          ).to eq("true")
        end
      end

      it "applies the cache after core finishes importing and accepts the optional uploads database" do
        post = Fabricate(:post)
        PostCustomField.create!(post:, name: "import_id", value: "123")
        Fabricate(:post_localization, post:, locale: "fr", raw: "Un paragraphe.")
        BulkImport::ContentCache.new.export(@cache_path)
        post.localizations.destroy_all
        uploads_path = File.join(File.dirname(@source_path), "uploads.db")
        SQLite3::Database.open(uploads_path) do |db|
          db.execute("CREATE TABLE uploads (id INTEGER)")
        end

        described_class.new(@source_path, uploads_path, cache_path: @cache_path).execute_after

        expect(post.localizations.reload.pluck(:locale, :raw)).to eq([["fr", "Un paragraphe."]])
      end

      it "invalidates translations only when the delta changed the source" do
        post = Fabricate(:post, locale: "en")
        PostCustomField.create!(post:, name: "import_id", value: "123")
        Fabricate(:post_localization, post:, locale: "fr")
        Fabricate(:topic_localization, topic: post.topic, locale: "fr")
        BulkImport::ContentCache.new.export(@cache_path)
        unrelated = Fabricate(:post)
        Fabricate(:post_localization, post: unrelated, locale: "fr")
        importer_class =
          Class.new(described_class) do
            def delta_import?
              true
            end
          end
        importer = importer_class.new(@source_path, cache_path: @cache_path)
        SQLite3::Database.open(@source_path) { |db| db.execute("INSERT INTO posts VALUES (123)") }
        importer.load_imported_ids
        importer.start_delta_entity(:posts, "posts", :posts, post.id)
        importer.start_delta_entity(:topics, "topics", :topics, post.topic_id)
        unrelated.update_column(:raw, "Edited outside this import")
        post.update_column(:raw, "Edited by the delta")
        importer.record_delta_updates(:posts, updated_keys: [post.id])
        importer.execute_after

        expect(post.localizations.reload).to be_empty
        expect(post.reload.locale).to be_nil
        expect(post.topic.localizations.reload).to be_empty
        expect(unrelated.localizations.reload.pluck(:locale)).to eq(["fr"])
      end
    end
  end
end
