# frozen_string_literal: true

RSpec.describe DbHelper do
  fab!(:sidebar_url1) { Fabricate(:sidebar_url, name: "short-sidebar-url") }
  fab!(:sidebar_url2) { Fabricate(:sidebar_url, name: "another-sidebar-url") }
  let(:sidebar_url_name_limit) { SidebarUrl.columns_hash["name"].limit }
  let(:long_sidebar_url_name) { "a" * (sidebar_url_name_limit + 1) }

  describe ".remap" do
    it "remaps the columns" do
      post = Fabricate(:post, cooked: "this is a specialcode that I included")
      post_attributes = post.reload.attributes

      badge = Fabricate(:badge, query: "specialcode")
      badge_attributes = badge.reload.attributes

      DbHelper.remap("specialcode", "codespecial")

      post.reload

      expect(post.cooked).to include("codespecial")

      badge.reload

      expect(badge.query).to eq("codespecial")

      expect(badge_attributes.except("query")).to eq(badge.attributes.except("query"))
    end

    context "with unique index collisions" do
      it "deletes stale rows that would collide instead of aborting the remap" do
        stale = Fabricate(:custom_emoji, name: "old-domain")
        existing = Fabricate(:custom_emoji, name: "new-domain")
        lonely = Fabricate(:custom_emoji, name: "old-domain-two")

        expect { DbHelper.remap("old-domain", "new-domain") }.not_to raise_error

        expect(CustomEmoji.exists?(existing.id)).to eq(true)
        expect(CustomEmoji.exists?(stale.id)).to eq(false)
        expect(lonely.reload.name).to eq("new-domain-two")
      end

      it "merges collisions on multi-column unique indexes" do
        # Stands in for chat_message_links' UNIQUE (chat_message_id, url),
        # which belongs to the chat plugin and cannot be used in a core spec.
        # The name is unique per runner because remap scans every public
        # table, and parallel spec runners share the database.
        table = "tmp_remap_uq_#{Process.pid}_#{SecureRandom.hex(4)}"
        DB.exec("CREATE TABLE #{table} (message_ref integer, url text)")
        DB.exec("CREATE UNIQUE INDEX #{table}_uq ON #{table} (message_ref, url)")
        DB.exec(<<~SQL)
          INSERT INTO #{table}
          VALUES (1, 'https://old.example.com/'),
                 (1, 'https://new.example.com/'),
                 (2, 'https://old.example.com/')
        SQL

        begin
          DbHelper.remap("old.example", "new.example")

          rows = DB.query_single("SELECT message_ref || '|' || url FROM #{table} ORDER BY 1")
          # (1, old) collided with the existing (1, new) after transform and
          # was deleted; (2, old) had no collision and was renamed.
          expect(rows).to eq(%w[1|https://new.example.com/ 2|https://new.example.com/])
        ensure
          DB.exec("DROP TABLE IF EXISTS #{table}")
        end
      end
    end

    it "allows tables to be excluded from scanning" do
      post = Fabricate(:post, cooked: "test")

      DbHelper.remap("test", "something else", excluded_tables: %w[posts])

      expect(post.reload.cooked).to eq("test")
    end

    it "does not remap readonly columns" do
      post = Fabricate(:post, raw: "This is a test", cooked: "This is a test")

      Migration::ColumnDropper.mark_readonly("posts", "cooked")

      DbHelper.remap("test", "something else")

      post.reload

      expect(post.raw).to eq("This is a something else")
      expect(post.cooked).to eq("This is a test")

      DB.exec "DROP FUNCTION #{Migration::BaseDropper.readonly_function_name("posts", "cooked")} CASCADE"
    end

    context "when skip_max_length_violations is false" do
      it "raises an exception if remap exceeds column length constraint by default" do
        expect { DbHelper.remap("sidebar-url", long_sidebar_url_name) }.to raise_error(
          PG::StringDataRightTruncation,
          /value too long.*table: sidebar_urls,.*name/,
        )
      end
    end

    context "when skip_max_length_violations is true" do
      it "skips a remap eligible row if new value exceeds column length constraint" do
        DbHelper.remap("sidebar-url", long_sidebar_url_name, skip_max_length_violations: true)

        sidebar_url1.reload
        sidebar_url2.reload

        expect(sidebar_url1.name).to eq("short-sidebar-url")
        expect(sidebar_url2.name).to eq("another-sidebar-url")
      end

      it "logs skipped remaps due to max length constraints when verbose is true" do
        expect {
          DbHelper.remap(
            "sidebar-url",
            long_sidebar_url_name,
            verbose: true,
            skip_max_length_violations: true,
          )
        }.to output(/SKIPPED:/).to_stdout

        sidebar_url1.reload
        sidebar_url2.reload

        expect(sidebar_url1.name).to eq("short-sidebar-url")
        expect(sidebar_url2.name).to eq("another-sidebar-url")
      end

      it "protects each length-constrained column independently on the same row" do
        value_limit = SidebarUrl.columns_hash["value"].limit
        # name(80) will fit after remap, value(1000) will overflow.
        row =
          SidebarUrl.create!(
            icon: "link",
            name: "TOK-name",
            value: "TOK" + ("x" * (value_limit - 3)),
          )

        expect {
          DbHelper.remap("TOK", "TOKENEXPANDED", skip_max_length_violations: true)
        }.not_to raise_error

        row.reload
        expect(row.name).to eq("TOKENEXPANDED-name")
        expect(row.value).to eq("TOK" + ("x" * (value_limit - 3)))
      end
    end
  end

  describe ".regexp_replace" do
    it "remaps the columns" do
      post = Fabricate(:post, raw: "this is a [img]test[/img] post")

      DbHelper.regexp_replace("\\[img\\]test\\[/img\\]", "[img]something[/img]")

      expect(post.reload.raw).to include("[img]something[/img]")
    end

    context "when skip_max_length_violations is false" do
      it "raises an exception if regexp_replace exceeds column length constraint by default" do
        expect { DbHelper.regexp_replace("sidebar-url", long_sidebar_url_name) }.to raise_error(
          PG::StringDataRightTruncation,
          /value too long.*table: sidebar_urls,.*name/,
        )
      end
    end

    context "when skip_max_length_violations is true" do
      it "skips regexp_replace eligible rows if new value exceeds column length constraint" do
        DbHelper.regexp_replace(
          "sidebar-url",
          long_sidebar_url_name,
          skip_max_length_violations: true,
        )

        sidebar_url1.reload
        sidebar_url2.reload

        expect(sidebar_url1.name).to eq("short-sidebar-url")
        expect(sidebar_url2.name).to eq("another-sidebar-url")
      end

      it "logs skipped regexp_replace due to max length constraints when verbose is true" do
        expect {
          DbHelper.regexp_replace(
            "sidebar-url",
            long_sidebar_url_name,
            verbose: true,
            skip_max_length_violations: true,
          )
        }.to output(/SKIPPED:/).to_stdout

        sidebar_url1.reload
        sidebar_url2.reload

        expect(sidebar_url1.name).to eq("short-sidebar-url")
        expect(sidebar_url2.name).to eq("another-sidebar-url")
      end

      it "protects each length-constrained column independently on the same row" do
        value_limit = SidebarUrl.columns_hash["value"].limit
        row =
          SidebarUrl.create!(
            icon: "link",
            name: "TOK-name",
            value: "TOK" + ("x" * (value_limit - 3)),
          )

        expect {
          DbHelper.regexp_replace("TOK", "TOKENEXPANDED", skip_max_length_violations: true)
        }.not_to raise_error

        row.reload
        expect(row.name).to eq("TOKENEXPANDED-name")
        expect(row.value).to eq("TOK" + ("x" * (value_limit - 3)))
      end
    end
  end
end
