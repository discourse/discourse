# frozen_string_literal: true

merger_dependencies_available =
  begin
    require "redcarpet"
    true
  rescue LoadError
    false
  end

if merger_dependencies_available
  require_relative "../../../script/bulk_import/discourse_merger"

  RSpec.describe BulkImport::DiscourseMerger do
    # The constructor opens raw PG connections to a source and destination
    # database, so specs build an instance without it and set only the state
    # the method under test reads.
    def build_merger(**ivars)
      described_class.allocate.tap do |merger|
        ivars.each { |name, value| merger.instance_variable_set(:"@#{name}", value) }
      end
    end

    it "does not start a merge when the script is merely required" do
      expect(described_class).to respond_to(:new)
    end

    describe "#fix_category_descriptions" do
      fab!(:category)
      fab!(:old_description_topic, :topic)
      fab!(:new_description_topic, :topic)

      let(:merger) do
        build_merger(
          categories: {
            999_999 => category.id,
          },
          topics: {
            old_description_topic.id => new_description_topic.id,
          },
        )
      end

      before do
        category.update_columns(topic_id: old_description_topic.id)
        category.custom_fields["import_id"] = "999999"
        category.save_custom_fields
      end

      it "remaps the description topic of merged categories" do
        merger.fix_category_descriptions

        expect(category.reload.topic_id).to eq(new_description_topic.id)
      end

      it "remaps categories whose copied attributes no longer pass validation" do
        category.update_columns(color: "zzzzzz")

        merger.fix_category_descriptions

        expect(category.reload.topic_id).to eq(new_description_topic.id)
      end
    end

    describe "#fix_polls" do
      fab!(:post)

      # Core specs run without plugins loaded, so the poll plugin is stood in for.
      before do
        poll = Struct.new(:post_id).new(post.id)
        poll_model = Class.new { define_singleton_method(:find_by_id) { |id| poll if id == 10 } }

        RSpec::Mocks::ConstantMutator.stub("DiscoursePoll::HAS_POLLS", "has_polls")
        RSpec::Mocks::ConstantMutator.stub("Poll", poll_model)
      end

      def has_polls_flag?(post)
        PostCustomField.exists?(post_id: post.id, name: "has_polls")
      end

      it "flags the posts of merged polls" do
        build_merger(polls: { "1" => 10 }).fix_polls

        expect(has_polls_flag?(post)).to eq(true)
      end

      it "flags polls on deleted posts" do
        post.trash!

        build_merger(polls: { "1" => 10 }).fix_polls

        expect(has_polls_flag?(post)).to eq(true)
      end

      it "skips polls that were not copied" do
        expect { build_merger(polls: { "1" => 11 }).fix_polls }.not_to raise_error
      end
    end

    describe "#fix_primary_keys" do
      fab!(:post_custom_field) { PostCustomField.create!(post: Fabricate(:post), name: "a") }

      let(:sequence_name) { PostCustomField.sequence_name }

      def last_sequence_value
        DB.query_single("SELECT last_value FROM #{sequence_name}").first
      end

      def fix_primary_keys(val)
        build_merger(
          raw_connection: ActiveRecord::Base.connection.raw_connection,
          sequences: {
            sequence_name => val,
          },
        ).fix_primary_keys
      end

      it "does not move a sequence below the ids already in the table" do
        fix_primary_keys(1)

        expect(last_sequence_value).to be > post_custom_field.id
      end

      it "advances a sequence to the counter of the copied rows" do
        val = post_custom_field.id + 100

        fix_primary_keys(val)

        expect(last_sequence_value).to eq(val)
      end
    end

    describe "#fix_featured_topic" do
      fab!(:existing_user, :user)
      fab!(:merged_user, :user)
      fab!(:old_topic, :topic)
      fab!(:new_topic, :topic)

      let(:merger) do
        build_merger(first_new_user_id: merged_user.id, topics: { old_topic.id => new_topic.id })
      end

      before do
        existing_user.user_profile.update_columns(featured_topic_id: old_topic.id)
        merged_user.user_profile.update_columns(featured_topic_id: old_topic.id)
      end

      it "remaps the featured topic of merged users only" do
        merger.fix_featured_topic

        expect(merged_user.user_profile.reload.featured_topic_id).to eq(new_topic.id)
        expect(existing_user.user_profile.reload.featured_topic_id).to eq(old_topic.id)
      end

      it "remaps profiles whose copied attributes no longer pass validation" do
        merged_user.user_profile.update_columns(bio_raw: "a" * 3001)

        merger.fix_featured_topic

        expect(merged_user.user_profile.reload.featured_topic_id).to eq(new_topic.id)
      end
    end

    describe "#fix_user_upload" do
      fab!(:merged_user, :user)
      fab!(:old_upload, :upload)
      fab!(:new_upload, :upload)

      let(:merger) { build_merger(first_new_user_id: merged_user.id) }

      before do
        merged_user.update_columns(uploaded_avatar_id: old_upload.id)
        allow(merger).to receive(:upload_id_from_imported_id).with(old_upload.id).and_return(
          new_upload.id,
        )
      end

      it "remaps the avatar of merged users whose copied attributes no longer pass validation" do
        merged_user.primary_email.delete

        merger.fix_user_upload

        expect(merged_user.reload.uploaded_avatar_id).to eq(new_upload.id)
      end
    end

    def source_returning(rows)
      instance_double(PG::Connection, exec: rows)
    end

    describe "#copy_user_stuff" do
      it "leaves push subscriptions behind even if a source token ID exists in the destination" do
        merged_user = Fabricate(:user)
        existing = Fabricate(:bound_push_subscription)
        source_row =
          PushSubscription
            .column_names
            .index_with { |column| existing.read_attribute_before_type_cast(column)&.to_s }
            .merge("user_id" => "42")
        source = instance_double(PG::Connection)
        allow(source).to receive(:exec) { |sql|
          sql.end_with?("FROM push_subscriptions") ? [source_row] : []
        }
        merger =
          build_merger(
            raw_connection: ActiveRecord::Base.connection.raw_connection,
            encoder: PG::TextEncoder::CopyRow.new,
            merged_user_ids: [],
            sequences: {
            },
            users: {
              42 => merged_user.id,
            },
          )
        allow(merger).to receive(:source_raw_connection).and_return(source)
        allow(merger).to receive(:puts)

        merger.copy_user_stuff

        expect(
          PushSubscription.where(user_id: [merged_user.id, existing.user_id]),
        ).to contain_exactly(existing)
      end
    end

    describe "#merge_same_named_rows" do
      fab!(:destination_group) { Fabricate(:group, name: "support_team") }
      fab!(:other_group, :group)

      def copied_rows(sql)
        DB.query_hash(sql).to_h { |row| [row["id"], row["name"]] }
      end

      it "maps same-named source rows onto the destination row and excludes them from the copy" do
        groups = {}
        merger = build_merger(groups:)
        allow(merger).to receive(:source_raw_connection).and_return(
          source_returning([{ "id" => other_group.id.to_s, "name" => "Support_Team" }]),
        )

        sql = nil
        expect {
          sql =
            merger.merge_same_named_rows(
              Group,
              groups,
              where: "automatic = false",
              max_name_length: 20,
            )
        }.to output(
          /WARNING: merged 1 groups .*: Support_Team\n.*SEPARATE_SAME_NAMED_GROUPS=1/,
        ).to_stdout

        expect(groups).to eq(other_group.id => destination_group.id)
        copied_ids = copied_rows(sql).keys
        expect(copied_ids).to include(destination_group.id)
        expect(copied_ids).not_to include(other_group.id)
        expect(copied_ids).not_to include(*Group::AUTO_GROUPS.values)
      end

      it "selects every row when no names collide" do
        tag_group = Fabricate(:tag_group, name: "Staff only")
        tag_groups = {}
        merger = build_merger(tag_groups:)
        allow(merger).to receive(:source_raw_connection).and_return(
          source_returning([{ "id" => "42", "name" => "Something else" }]),
        )

        sql = nil
        expect {
          sql = merger.merge_same_named_rows(TagGroup, tag_groups, max_name_length: 100)
        }.not_to output.to_stdout

        expect(tag_groups).to be_empty
        expect(copied_rows(sql)).to eq(tag_group.id => "Staff only")
      end

      context "when SEPARATE_SAME_NAMED_GROUPS is enabled" do
        it "copies same-named source rows under the first free name" do
          Fabricate(:group, name: "Support_Team_1")
          groups = {}
          merger = build_merger(groups:, separate_same_named_groups: true)
          allow(merger).to receive(:source_raw_connection).and_return(
            source_returning(
              [
                { "id" => other_group.id.to_s, "name" => "Support_Team" },
                { "id" => "4242", "name" => "support_team_2" },
              ],
            ),
          )

          sql = nil
          expect {
            sql =
              merger.merge_same_named_rows(
                Group,
                groups,
                where: "automatic = false",
                max_name_length: 20,
              )
          }.not_to output.to_stdout

          expect(groups).to be_empty
          expect(copied_rows(sql)).to include(
            other_group.id => "Support_Team_3",
            destination_group.id => "support_team",
          )
        end

        it "shortens the name to fit the maximum length" do
          groups = {}
          merger = build_merger(groups:, separate_same_named_groups: true)
          allow(merger).to receive(:source_raw_connection).and_return(
            source_returning([{ "id" => other_group.id.to_s, "name" => "SUPPORT_TEAM" }]),
          )

          sql =
            merger.merge_same_named_rows(
              Group,
              groups,
              where: "automatic = false",
              max_name_length: 12,
            )

          expect(copied_rows(sql)[other_group.id]).to eq("SUPPORT_TE_1")
        end
      end
    end

    describe "join table dedupe guards" do
      fab!(:user)
      fab!(:other_user, :user)
      fab!(:category)
      fab!(:other_category, :category)
      fab!(:tag)
      fab!(:other_tag, :tag)
      fab!(:tag_group)
      fab!(:other_tag_group, :tag_group)
      fab!(:group)
      fab!(:upload)
      fab!(:post)

      let(:merger) { build_merger }

      def expect_guard(method, existing:, other:)
        expect(merger.public_send(method, existing.stringify_keys)).to be_nil
        expect(merger.public_send(method, other.stringify_keys)).to eq(other.stringify_keys)
      end

      it "skips tag group memberships the destination already has" do
        TagGroupMembership.create!(tag_group:, tag:)

        expect_guard(
          :process_tag_group_membership,
          existing: {
            tag_group_id: tag_group.id,
            tag_id: tag.id,
          },
          other: {
            tag_group_id: tag_group.id,
            tag_id: other_tag.id,
          },
        )
      end

      it "skips category tag groups the destination already has" do
        CategoryTagGroup.create!(category:, tag_group:)

        expect_guard(
          :process_category_tag_group,
          existing: {
            category_id: category.id,
            tag_group_id: tag_group.id,
          },
          other: {
            category_id: other_category.id,
            tag_group_id: tag_group.id,
          },
        )
      end

      it "skips category required tag groups the destination already has" do
        CategoryRequiredTagGroup.create!(category:, tag_group:, min_count: 1)

        expect_guard(
          :process_category_required_tag_group,
          existing: {
            category_id: category.id,
            tag_group_id: tag_group.id,
          },
          other: {
            category_id: category.id,
            tag_group_id: other_tag_group.id,
          },
        )
      end

      it "skips tag group permissions the destination already has" do
        TagGroupPermission.create!(tag_group:, group:, permission_type: 1)

        expect_guard(
          :process_tag_group_permission,
          existing: {
            tag_group_id: tag_group.id,
            group_id: group.id,
          },
          other: {
            tag_group_id: other_tag_group.id,
            group_id: group.id,
          },
        )
      end

      it "skips group tag notification defaults the destination already has" do
        GroupTagNotificationDefault.create!(group:, tag:, notification_level: 1)

        expect_guard(
          :process_group_tag_notification_default,
          existing: {
            group_id: group.id,
            tag_id: tag.id,
          },
          other: {
            group_id: group.id,
            tag_id: other_tag.id,
          },
        )
      end

      it "skips group category notification defaults the destination already has" do
        GroupCategoryNotificationDefault.create!(group:, category:, notification_level: 1)

        expect_guard(
          :process_group_category_notification_default,
          existing: {
            group_id: group.id,
            category_id: category.id,
          },
          other: {
            group_id: group.id,
            category_id: other_category.id,
          },
        )
      end

      it "skips muted users the destination already has" do
        MutedUser.create!(user:, muted_user: other_user)

        expect_guard(
          :process_muted_user,
          existing: {
            user_id: user.id,
            muted_user_id: other_user.id,
          },
          other: {
            user_id: other_user.id,
            muted_user_id: user.id,
          },
        )
      end

      it "skips ignored users the destination already has" do
        IgnoredUser.create!(user:, ignored_user: other_user, expiring_at: 1.month.from_now)

        expect_guard(
          :process_ignored_user,
          existing: {
            user_id: user.id,
            ignored_user_id: other_user.id,
          },
          other: {
            user_id: other_user.id,
            ignored_user_id: user.id,
          },
        )
      end

      it "skips user uploads the destination already has" do
        UserUpload.create!(upload:, user:)

        expect_guard(
          :process_user_upload,
          existing: {
            upload_id: upload.id,
            user_id: user.id,
          },
          other: {
            upload_id: upload.id,
            user_id: other_user.id,
          },
        )
      end

      it "skips category users the destination already has" do
        CategoryUser.create!(category:, user:, notification_level: 1)

        expect_guard(
          :process_category_user,
          existing: {
            category_id: category.id,
            user_id: user.id,
          },
          other: {
            category_id: other_category.id,
            user_id: user.id,
          },
        )
      end

      it "skips upload references the destination already has" do
        UploadReference.create!(upload:, target: post)

        expect_guard(
          :process_upload_reference,
          existing: {
            upload_id: upload.id,
            target_type: "Post",
            target_id: post.id,
          },
          other: {
            upload_id: upload.id,
            target_type: "User",
            target_id: post.id,
          },
        )
      end

      it "skips category search data the destination already has" do
        CategorySearchData.where(category_id: category.id).delete_all
        CategorySearchData.create!(category_id: category.id, search_data: "existing")
        CategorySearchData.where(category_id: other_category.id).delete_all

        expect_guard(
          :process_category_search_data,
          existing: {
            category_id: category.id,
          },
          other: {
            category_id: other_category.id,
          },
        )
      end
    end

    describe "#copy_uploads" do
      fab!(:user)
      fab!(:existing_upload) { Fabricate(:upload, user:) }

      let(:copied_rows) { [] }
      let(:destination_connection) do
        rows = copied_rows
        Class
          .new do
            define_method(:copy_data) { |_sql, _encoder, &block| block.call }
            define_method(:put_copy_data) { |values| rows << values }
          end
          .new
      end

      def upload_row(upload, id:, sha1:)
        Upload
          .columns
          .map(&:name)
          .index_with { |column| upload.read_attribute_before_type_cast(column)&.to_s }
          .merge("id" => id.to_s, "sha1" => sha1)
      end

      it "maps source uploads that already exist in the destination onto the existing upload" do
        uploads = {}
        merger =
          build_merger(
            raw_connection: destination_connection,
            encoder: nil,
            uploads:,
            users: {
              user.id => user.id,
            },
            sequences: {
            },
            uploads_path: "/nonexistent",
          )
        allow(FileUtils).to receive(:cp_r)
        allow(merger).to receive(:source_raw_connection).and_return(
          source_returning(
            [
              upload_row(existing_upload, id: 500, sha1: existing_upload.sha1),
              upload_row(existing_upload, id: 501, sha1: "new-sha1"),
            ],
          ),
        )

        merger.copy_uploads

        expect(uploads[500]).to eq(existing_upload.id)
        expect(uploads[501]).to be > existing_upload.id
        expect(copied_rows.map { |values| values[Upload.column_names.index("sha1")] }).to eq(
          ["new-sha1"],
        )
      end
    end

    describe "#process_topic" do
      let(:globally_pinned_row) do
        {
          "category_id" => "1",
          "archetype" => "regular",
          "pinned_globally" => "t",
          "pinned_at" => "2024-01-01 00:00:00",
          "pinned_until" => "2030-01-01 00:00:00",
        }
      end

      let(:category_pinned_row) do
        {
          "category_id" => "1",
          "archetype" => "regular",
          "pinned_globally" => "f",
          "pinned_at" => "2024-01-01 00:00:00",
          "pinned_until" => nil,
        }
      end

      def process(row, ignore_global_pins:)
        merger = build_merger(users: {}, ignore_global_pins:)
        merger.process_topic(ActiveSupport::HashWithIndifferentAccess.new(row))
      end

      context "when IGNORE_GLOBAL_PINS is enabled" do
        it "unpins globally pinned topics" do
          topic = process(globally_pinned_row, ignore_global_pins: true)

          expect(topic["pinned_globally"]).to eq("f")
          expect(topic["pinned_at"]).to be_nil
          expect(topic["pinned_until"]).to be_nil
        end

        it "keeps topics pinned within their category" do
          topic = process(category_pinned_row, ignore_global_pins: true)

          expect(topic["pinned_globally"]).to eq("f")
          expect(topic["pinned_at"]).to eq("2024-01-01 00:00:00")
        end
      end

      context "when IGNORE_GLOBAL_PINS is disabled" do
        it "keeps globally pinned topics pinned" do
          topic = process(globally_pinned_row, ignore_global_pins: false)

          expect(topic["pinned_globally"]).to eq("t")
          expect(topic["pinned_at"]).to eq("2024-01-01 00:00:00")
          expect(topic["pinned_until"]).to eq("2030-01-01 00:00:00")
        end
      end
    end

    describe "#copy_model" do
      let(:source_tables) { {} }
      let(:merger) do
        build_merger(
          raw_connection: ActiveRecord::Base.connection.raw_connection,
          encoder: PG::TextEncoder::CopyRow.new,
          merged_user_ids: [],
          sequences: {
          },
          users: {
          },
          groups: {
          },
          categories: {
          },
          topics: {
          },
          posts: {
          },
          tags: {
          },
          tag_groups: {
          },
          uploads: {
          },
          badges: {
          },
          badge_groupings: {
          },
          polls: {
          },
          poll_options: {
          },
          auto_group_ids: Group::AUTO_GROUPS.values,
        )
      end

      # Rows come back from PG as string-valued hashes in column order.
      def add_source_row(klass, **values)
        row = klass.column_names.index_with { nil }
        row.merge!(values.transform_keys(&:to_s).transform_values { |value| value&.to_s })
        (source_tables[klass.table_name] ||= []) << row
      end

      before do
        source = instance_double(PG::Connection)
        allow(source).to receive(:exec) do |sql|
          source_tables[sql[/FROM\s+(\w+)/i, 1]] || []
        end
        allow(merger).to receive(:source_raw_connection).and_return(source)
        allow(merger).to receive(:puts)
      end

      it "copies only upload references with a mapped target" do
        upload = Fabricate(:upload)
        destination = instance_double(PG::Connection)
        allow(destination).to receive(:copy_data).and_yield
        copied = []
        allow(destination).to receive(:put_copy_data) do |values|
          copied << UploadReference
            .column_names
            .zip(values)
            .to_h
            .values_at("target_type", "target_id")
        end
        merger.instance_variable_set(:@raw_connection, destination)
        allow(merger).to receive(:upload_id_from_imported_id).with("5").and_return(upload.id)
        allow(merger).to receive(:user_id_from_imported_id).with("1").and_return(101)
        allow(merger).to receive(:avatar_id_from_imported_id).with("1").and_return(201)
        allow(merger).to receive(:post_id_from_imported_id).with("1").and_return(301)
        allow(merger).to receive(:post_id_from_imported_id).with("2").and_return(nil)

        %w[UserProfile User UserAvatar Post Category Post].each_with_index do |type, index|
          add_source_row(
            UploadReference,
            id: index + 1,
            upload_id: 5,
            target_type: type,
            target_id: index == 5 ? 2 : 1,
            created_at: Time.now.utc.to_formatted_s(:db),
            updated_at: Time.now.utc.to_formatted_s(:db),
          )
        end

        merger.copy_upload_references

        expect(copied).to contain_exactly(
          ["UserProfile", 101],
          ["User", 101],
          ["UserAvatar", 201],
          ["Post", 301],
        )
      end

      it "registers mappings that the lookup helpers can resolve" do
        category = Fabricate(:category)
        merger.instance_variable_get(:@categories)[42] = category.id
        timestamp = 1.day.ago.to_formatted_s(:db)

        add_source_row(
          TagGroup,
          id: 7,
          name: "Colors",
          created_at: timestamp,
          updated_at: timestamp,
        )
        add_source_row(
          CategoryTagGroup,
          id: 3,
          category_id: 42,
          tag_group_id: 7,
          created_at: timestamp,
          updated_at: timestamp,
        )
        add_source_row(
          BadgeGrouping,
          id: 5,
          name: "Extra",
          position: 20,
          created_at: timestamp,
          updated_at: timestamp,
        )

        merger.copy_model(TagGroup, mapping: merger.instance_variable_get(:@tag_groups))
        merger.copy_model(CategoryTagGroup, skip_processing: true)
        merger.copy_model(
          BadgeGrouping,
          mapping: merger.instance_variable_get(:@badge_groupings),
          skip_processing: true,
        )

        tag_group = TagGroup.find_by!(name: "Colors")
        expect(merger.tag_group_id_from_imported_id("7")).to eq(tag_group.id)
        expect(CategoryTagGroup.where(category_id: category.id).pluck(:tag_group_id)).to eq(
          [tag_group.id],
        )
        expect(merger.badge_grouping_id_from_imported_id("5")).to eq(
          BadgeGrouping.find_by!(name: "Extra").id,
        )
      end

      it "ignores the converter pipeline's processors inherited from Base" do
        user = Fabricate(:user)
        topic = Fabricate(:private_message_topic)
        merger.instance_variable_get(:@users)[21] = user.id
        merger.instance_variable_get(:@topics)[31] = topic.id
        created_at = Time.zone.parse("2020-01-02 03:04:05")

        add_source_row(
          TopicAllowedUser,
          id: 6,
          user_id: 21,
          topic_id: 31,
          created_at: created_at.to_formatted_s(:db),
          updated_at: created_at.to_formatted_s(:db),
        )

        merger.copy_model(TopicAllowedUser)

        expect(TopicAllowedUser.find_by!(topic: topic, user: user).created_at).to eq_time(
          created_at,
        )
      end

      it "still runs processors defined by the merger" do
        tag = Fabricate(:tag)
        merger.instance_variable_get(:@tags)[9] = tag.id
        timestamp = 1.day.ago.to_formatted_s(:db)

        add_source_row(
          TagGroup,
          id: 7,
          name: "Colors",
          parent_tag_id: 9,
          created_at: timestamp,
          updated_at: timestamp,
        )

        merger.copy_model(TagGroup, mapping: merger.instance_variable_get(:@tag_groups))

        expect(TagGroup.find_by!(name: "Colors").parent_tag_id).to eq(tag.id)
      end

      it "maps only the rows that a processor keeps" do
        timestamp = 1.day.ago.to_formatted_s(:db)
        add_source_row(TagGroup, id: 7, name: "Kept", created_at: timestamp, updated_at: timestamp)
        add_source_row(
          TagGroup,
          id: 8,
          name: "Skipped",
          created_at: timestamp,
          updated_at: timestamp,
        )
        allow(merger).to receive(:process_tag_group) do |tag_group|
          tag_group unless tag_group["name"] == "Skipped"
        end

        merger.copy_model(TagGroup, mapping: merger.instance_variable_get(:@tag_groups))

        expect(merger.tag_group_id_from_imported_id(7)).to eq(TagGroup.find_by!(name: "Kept").id)
        expect(merger.tag_group_id_from_imported_id(8)).to be_nil
      end
    end
  end
end
