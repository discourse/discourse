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
      it "merges stale chat link rows that would collide after the remap" do
        # chat_message_links ships in structure.sql with no foreign keys, so
        # the rows can be inserted directly whether or not the chat plugin is
        # loaded; message ids below are unused otherwise.
        first_message_id = 999_999
        DB.exec("DELETE FROM chat_message_links WHERE chat_message_id >= ?", first_message_id)
        DB.exec(<<~SQL)
          INSERT INTO chat_message_links (chat_message_id, url, created_at, updated_at)
          VALUES (#{first_message_id}, 'https://oldbrand.example/', NOW(), NOW()),
                 (#{first_message_id}, 'https://newbrand.example/', NOW(), NOW()),
                 (#{first_message_id + 1}, 'https://oldbrand.example/', NOW(), NOW())
        SQL

        expect { DbHelper.remap("oldbrand.example", "newbrand.example") }.not_to raise_error

        rows = DB.query_hash(<<~SQL, id: first_message_id)
          SELECT chat_message_id, url
            FROM chat_message_links
           WHERE chat_message_id >= :id
           ORDER BY chat_message_id, url
        SQL
        # The old-brand row of the first message collided with that message's
        # existing new-brand row after the transform and was deleted; the
        # lone old-brand row of the second message was renamed.
        expect(rows).to eq(
          [
            { "chat_message_id" => first_message_id, "url" => "https://newbrand.example/" },
            { "chat_message_id" => first_message_id + 1, "url" => "https://newbrand.example/" },
          ],
        )
      end

      it "still aborts, deleting nothing, when a collision happens outside the mergeable tables" do
        Fabricate(:custom_emoji, name: "old-domain")
        Fabricate(:custom_emoji, name: "new-domain")

        # The raise itself is the discriminator: the merge path deletes the
        # colliding row and completes without one. Querying afterward is not
        # possible in the aborted transaction the violation leaves behind.
        expect { DbHelper.remap("old-domain", "new-domain") }.to raise_error(PG::UniqueViolation)
      end

      it "does not delete a user whose username would collide with an existing account" do
        Fabricate(:user, username: "oldbrand")
        Fabricate(:user, username: "newbrand")

        # Same discriminator as above: deleting through the unique username
        # index (the first cut of this change) let remap finish instead of
        # raising, taking the old-brand account's row with it.
        expect { DbHelper.remap("oldbrand", "newbrand") }.to raise_error(PG::UniqueViolation)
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
