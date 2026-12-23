# frozen_string_literal: true

RSpec.describe Boards::Api::BoardsController do
  fab!(:admin)
  fab!(:reader, :user)
  fab!(:writer, :user)
  fab!(:manager, :user)
  fab!(:outsider, :user)
  fab!(:read_group, :group)
  fab!(:write_group, :group)
  fab!(:manage_group, :group)
  fab!(:category) { Fabricate(:category, name: "General") }

  before do
    enable_current_plugin
    SiteSetting.boards_manage_board_allowed_groups = manage_group.id.to_s
    read_group.add(reader)
    write_group.add(writer)
    manage_group.add(manager)
  end

  describe "GET /boards/api/boards" do
    it "returns only boards visible to the current user" do
      other_group = Fabricate(:group)

      visible = Fabricate(:boards_board, name: "Visible", slug: "visible", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: visible,
        permission: "view",
        groups: [read_group],
      )
      hidden = Fabricate(:boards_board, name: "Hidden", slug: "hidden", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: hidden,
        permission: "view",
        groups: [other_group],
      )

      visible.columns.create!(title: "One", position: 0)

      sign_in(reader)
      get "/boards/api/boards.json"

      expect(response.status).to eq(200)
      slugs = response.parsed_body["boards"].map { |b| b["slug"] }
      expect(slugs).to contain_exactly("visible")
    end

    it "returns all boards for admins" do
      other_group = Fabricate(:group)

      private_board = Fabricate(:boards_board, name: "Private", slug: "private", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: private_board,
        permission: "view",
        groups: [other_group],
      )

      sign_in(admin)
      get "/boards/api/boards.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["boards"].length).to eq(1)
    end

    it "limits boards to the requested permissions" do
      board_editable =
        Fabricate(:boards_board, name: "Editable", slug: "editable", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board_editable,
        permission: "edit",
        groups: [write_group],
      )
      board_view_only =
        Fabricate(:boards_board, name: "View Only", slug: "view-only", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board_view_only,
        permission: "view",
        groups: [write_group],
      )

      sign_in(writer)
      get "/boards/api/boards.json", params: { allowed_permissions: "edit" }

      expect(response.status).to eq(200)
      slugs = response.parsed_body["boards"].map { |b| b["slug"] }
      expect(slugs).to contain_exactly("editable")
    end

    it "returns owners for every board with one batched ACL lookup" do
      co_owner = Fabricate(:user)
      first_board = Fabricate(:boards_board, name: "First", created_by: admin)
      second_board = Fabricate(:boards_board, name: "Second", created_by: co_owner)
      AccessControlList.find_by!(target: first_board, permission: Acl::Permissions::OWNER).update!(
        allowed_user_ids: [admin.id, co_owner.id],
      )

      sign_in(admin)
      queries = track_sql_queries { get "/boards/api/boards.json" }

      boards = response.parsed_body["boards"].index_by { |board| board["id"] }
      expect(boards[first_board.id]["owners"].pluck("id")).to contain_exactly(admin.id, co_owner.id)
      expect(boards[second_board.id]["owners"].pluck("id")).to contain_exactly(co_owner.id)

      owner_acl_queries = queries.grep(/FROM "access_control_lists".*"target_id" IN .*"permission"/)
      expect(owner_acl_queries.size).to eq(1)
    end
  end

  describe "GET /boards/api/boards/available" do
    fab!(:topic)
    fab!(:board) { Fabricate(:boards_board, name: "Product", created_by: admin) }
    fab!(:backlog_column) { Fabricate(:boards_column, board:, title: "Backlog", position: 0) }
    fab!(:done_column) { Fabricate(:boards_column, board:, title: "Done", position: 1) }
    fab!(:topic_card) { Fabricate(:boards_topic_card, board:, column: backlog_column, topic:) }
    fab!(:other_board) { Fabricate(:boards_board, name: "Roadmap", created_by: admin) }
    fab!(:other_column) { Fabricate(:boards_column, board: other_board, title: "Next") }

    before do
      [board, other_board].each do |visible_board|
        Fabricate(
          :access_control_list_with_groups,
          target: visible_board,
          permission: "view",
          groups: [read_group],
        )
      end
    end

    it "returns the topic's board and column memberships" do
      sign_in(reader)

      get "/boards/api/boards/available.json", params: { topic_id: topic.id }

      expect(response.status).to eq(200)
      boards = response.parsed_body["boards"].index_by { |item| item["id"] }

      expect(boards[board.id]["topic_is_member"]).to eq(true)
      expect(
        boards[board.id]["columns"].to_h { |column| [column["id"], column["topic_is_member"]] },
      ).to eq(backlog_column.id => true, done_column.id => false)
      expect(boards[other_board.id]["topic_is_member"]).to eq(false)
      expect(boards[other_board.id]["columns"].sole["topic_is_member"]).to eq(false)
    end

    it "denies access when the user cannot see the topic" do
      private_category = Fabricate(:private_category, group: write_group)
      private_topic = Fabricate(:topic, category: private_category)
      sign_in(reader)

      get "/boards/api/boards/available.json", params: { topic_id: private_topic.id }

      expect(response.status).to eq(403)
    end
  end

  describe "GET /boards/api/boards/:id" do
    it "returns full board payload with columns and cards" do
      topic = Fabricate(:topic, category: category)
      board =
        Fabricate(
          :boards_board,
          name: "Sprint",
          slug: "sprint",
          show_tags: true,
          card_style: "detailed",
          category_ids: [category.id],
          created_by: admin,
        )
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "edit",
        groups: [write_group],
      )
      col = board.columns.create!(title: "Backlog", position: 0, icon: "list")
      board.cards.create!(
        card_type: :topic,
        topic_id: topic.id,
        column_id: col.id,
        position: 0,
        created_by_id: admin.id,
      )

      sign_in(writer)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      body = response.parsed_body

      board_data = body["board"]
      expect(board_data["name"]).to eq("Sprint")
      expect(board_data["can_write"]).to eq(true)
      expect(board_data["show_tags"]).to eq(true)
      expect(board_data["card_style"]).to eq("detailed")

      columns = body["columns"]
      expect(columns.length).to eq(1)
      expect(columns[0]["title"]).to eq("Backlog")
      expect(columns[0]["icon"]).to eq("list")
      expect(columns[0]["default_sort"]).to eq("priority")
      expect(columns[0]["cards"].length).to eq(1)

      card = columns[0]["cards"][0]
      expect(card["card_type"]).to eq("topic")
      expect(card["topic"]["title"]).to eq(topic.title)
      expect(card["topic"]["slug"]).to eq(topic.slug)
    end

    it "hides restricted board and column tags from users who can read the board" do
      hidden_tag = Fabricate(:tag, name: "security-internal")
      visible_tag = Fabricate(:tag, name: "public-roadmap")
      staff_tag_group =
        Fabricate(:tag_group, name: "Staff Boards Tags", tag_names: [hidden_tag.name])
      staff_tag_group.permissions = [
        [Group::AUTO_GROUPS[:staff], TagGroupPermission.permission_types[:full]],
      ]
      staff_tag_group.save!

      board =
        Fabricate(
          :boards_board,
          name: "Public Roadmap",
          slug: "public-roadmap",
          tag_ids: [hidden_tag.id, visible_tag.id],
          created_by: admin,
        )
      Fabricate(
        :access_control_list,
        target: board,
        permission: "view",
        allowed_group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
      )
      board.columns.create!(title: "Visible", position: 0, tag_id: visible_tag.id)
      board.columns.create!(title: "Hidden", position: 1, tag_id: hidden_tag.id)

      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      body = response.parsed_body

      expect(body["board"]["tag_ids"]).to contain_exactly(visible_tag.id)
      expect(body["board"]["tag_names"]).to contain_exactly(visible_tag.name)
      expect(body["board"]["columns"].map { |column| column["tag_id"] }).to contain_exactly(
        visible_tag.id,
        nil,
      )
      expect(body["board"]["columns"].map { |column| column["tag_name"] }).to contain_exactly(
        visible_tag.name,
        nil,
      )
      expect(body["columns"].map { |column| column["tag_id"] }).to contain_exactly(
        visible_tag.id,
        nil,
      )
      expect(body["columns"].map { |column| column["tag_name"] }).to contain_exactly(
        visible_tag.name,
        nil,
      )
      expect(response.body).not_to include(hidden_tag.name)
    end

    it "hides restricted tags attached to topic cards from anonymous board readers" do
      hidden_tag = Fabricate(:tag, name: "staff-topic")
      visible_tag = Fabricate(:tag, name: "public-topic")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      topic = Fabricate(:topic, category:, tags: [hidden_tag, visible_tag])
      board =
        Fabricate(
          :boards_board,
          name: "Public Roadmap",
          slug: "public-roadmap-topics",
          created_by: admin,
        )
      Fabricate(
        :access_control_list,
        target: board,
        permission: "view",
        allowed_group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
      )
      column = board.columns.create!(title: "Visible", position: 0)
      board.cards.create!(card_type: :topic, topic:, column:, position: 0, created_by: admin)

      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      topic_data = response.parsed_body["columns"].first["cards"].first["topic"]
      expect(topic_data["tags"]).to contain_exactly(visible_tag.name)
      expect(response.body).not_to include(hidden_tag.name)
    end

    it "uses one tag visibility query for all topic cards" do
      hidden_tag = Fabricate(:tag, name: "staff-topic")
      visible_tag = Fabricate(:tag, name: "public-topic")
      other_visible_tag = Fabricate(:tag, name: "another-public-topic")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      board =
        Fabricate(
          :boards_board,
          name: "Public Roadmap",
          slug: "public-roadmap-topic-tags",
          created_by: admin,
        )
      Fabricate(
        :access_control_list,
        target: board,
        permission: "view",
        allowed_group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
      )
      column = board.columns.create!(title: "Visible", position: 0)
      [visible_tag, other_visible_tag].each do |tag|
        topic = Fabricate(:topic, category:, tags: [hidden_tag, tag])
        board.cards.create!(
          card_type: :topic,
          topic:,
          column:,
          position: board.cards.count,
          created_by: admin,
        )
      end

      queries = track_sql_queries { get "/boards/api/boards/#{board.id}.json" }
      visibility_queries = queries.grep(/"tag_group_memberships"/)
      topic_tags =
        response.parsed_body["columns"].first["cards"].map { |card| card["topic"]["tags"] }

      expect(response.status).to eq(200)
      expect(topic_tags).to contain_exactly([visible_tag.name], [other_visible_tag.name])
      expect(visibility_queries.size).to eq(1)
    end

    it "hides restricted tags attached to floater cards from users who can read the board" do
      hidden_tag = Fabricate(:tag, name: "staff-floater")
      visible_tag = Fabricate(:tag, name: "public-floater")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      board =
        Fabricate(
          :boards_board,
          name: "Public Roadmap",
          slug: "public-roadmap-floaters",
          created_by: admin,
        )
      Fabricate(
        :access_control_list,
        target: board,
        permission: "view",
        allowed_group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
      )
      column = board.columns.create!(title: "Visible", position: 0)
      board.cards.create!(
        card_type: :floater,
        title: "Public card",
        tag_ids: [visible_tag.id, hidden_tag.id],
        column_id: column.id,
        position: 0,
        created_by_id: admin.id,
      )

      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      card = response.parsed_body["columns"].first["cards"].first
      expect(card["tag_ids"]).to contain_exactly(visible_tag.id)
      expect(card["tags"].map { |tag| tag["name"] }).to contain_exactly(visible_tag.name)
      expect(response.body).not_to include(hidden_tag.name)
    end

    it "includes can_manage for users in the manage group" do
      board =
        Fabricate(
          :boards_board,
          name: "Test",
          slug: "test-manage",
          created_by: admin,
          additional_manage_groups: [manage_group],
        )
      board.columns.create!(title: "Col", position: 0)

      sign_in(manager)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.parsed_body["board"]["can_manage"]).to eq(true)
    end

    it "includes can_manage for admins" do
      board = Fabricate(:boards_board, name: "Test", slug: "test-admin-manage", created_by: admin)
      board.columns.create!(title: "Col", position: 0)

      sign_in(admin)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.parsed_body["board"]["can_manage"]).to eq(true)
    end

    it "sets can_manage to false for users not in the manage group" do
      board = Fabricate(:boards_board, name: "Test", slug: "test-nomanage", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      board.columns.create!(title: "Col", position: 0)

      sign_in(reader)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.parsed_body["board"]["can_manage"]).to eq(false)
    end

    it "includes the owners' usernames and avatar templates" do
      board =
        Fabricate(:boards_board, name: "Creator Test", slug: "creator-test", created_by: admin)
      board.columns.create!(title: "Col", position: 0)

      sign_in(admin)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      owners = response.parsed_body["board"]["owners"]
      expect(owners.sole["username"]).to eq(admin.username)
      expect(owners.sole["avatar_template"]).to eq(admin.avatar_template)
    end

    it "includes topic details for detailed cards" do
      topic = Fabricate(:topic, category: category)
      board =
        Fabricate(
          :boards_board,
          name: "Detailed",
          slug: "detailed",
          card_style: "detailed",
          category_ids: [category.id],
          created_by: admin,
        )
      col = board.columns.create!(title: "Col", position: 0)
      board.cards.create!(
        card_type: :topic,
        topic_id: topic.id,
        column_id: col.id,
        position: 0,
        created_by_id: admin.id,
      )

      sign_in(admin)
      get "/boards/api/boards/#{board.id}.json"

      topic_data = response.parsed_body["columns"][0]["cards"][0]["topic"]
      expect(topic_data["image_url"]).to be_present.or be_nil
      expect(topic_data).to have_key("last_poster")
      expect(topic_data["bumped_at"]).to be_present
      expect(topic_data["category_id"]).to eq(category.id)
    end

    it "filters out topics the user cannot see" do
      private_category = Fabricate(:private_category, group: write_group)
      visible_topic = Fabricate(:topic, category: category)
      private_topic = Fabricate(:topic, category: private_category)

      board =
        Fabricate(
          :boards_board,
          name: "Mixed",
          slug: "mixed",
          category_ids: [category.id, private_category.id],
          created_by: admin,
        )
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      col = board.columns.create!(title: "Col", position: 0)

      board.cards.create!(
        card_type: :topic,
        topic_id: visible_topic.id,
        column_id: col.id,
        position: 0,
        created_by_id: admin.id,
      )
      board.cards.create!(
        card_type: :topic,
        topic_id: private_topic.id,
        column_id: col.id,
        position: 1,
        created_by_id: admin.id,
      )

      sign_in(reader)
      get "/boards/api/boards/#{board.id}.json"

      card_titles = response.parsed_body["columns"][0]["cards"].map { |c| c["topic"]["title"] }
      expect(card_titles).to include(visible_topic.title)
      expect(card_titles).not_to include(private_topic.title)
    end

    it "only includes unlisted topics for users who can see unlisted topics" do
      listed_topic = Fabricate(:topic, category: category)
      unlisted_topic = Fabricate(:topic, category: category, visible: false)

      board = Fabricate(:boards_board, name: "Manual", slug: "manual", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      column = board.columns.create!(title: "Col", position: 0)
      [listed_topic, unlisted_topic].each_with_index do |topic, position|
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: column.id,
          position: position,
          created_by_id: admin.id,
        )
      end

      sign_in(reader)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["columns"][0]["cards"].map { |c| c["topic_id"] }).to eq(
        [listed_topic.id],
      )
      expect(response.body).not_to include(unlisted_topic.title)

      sign_in(admin)
      get "/boards/api/boards/#{board.id}.json"

      expect(
        response.parsed_body["columns"][0]["cards"].map { |c| c["topic_id"] },
      ).to contain_exactly(listed_topic.id, unlisted_topic.id)
    end

    it "does not backfill cards into unconstrained columns even when the board filter matches" do
      topic = Fabricate(:topic, category: category)
      board =
        Fabricate(
          :boards_board,
          name: "Auto Board",
          slug: "auto-board",
          category_ids: [category.id],
          created_by: admin,
        )
      board.columns.create!(title: "Backlog", position: 0)

      sign_in(admin)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      cards = response.parsed_body["columns"][0]["cards"]
      expect(cards).to eq([])
      expect(board.cards.where(topic_id: topic.id)).to be_blank
    end

    it "orders columns by recency default sort order based on computed recency_at" do
      board =
        Fabricate(:boards_board, name: "Recent Board", slug: "recent-board", created_by: admin)
      col = board.columns.create!(title: "Done", position: 0, default_sort: "recency")
      old_card =
        board.cards.create!(
          card_type: :floater,
          title: "Old",
          column_id: col.id,
          position: 0,
          column_changed_at: 5.days.ago,
          created_by_id: admin.id,
        )
      new_card =
        board.cards.create!(
          card_type: :floater,
          title: "New",
          column_id: col.id,
          position: 10_000,
          column_changed_at: 5.days.ago,
          created_by_id: admin.id,
        )
      old_card.update_columns(updated_at: 4.days.ago)
      new_card.update_columns(updated_at: 1.hour.ago)

      sign_in(admin)
      get "/boards/api/boards/#{board.id}.json"

      card_titles = response.parsed_body["columns"][0]["cards"].map { |card| card["title"] }
      expect(card_titles).to eq(%w[New Old])
      expect(response.parsed_body["columns"][0]["cards"][0]["recency_at"]).to be_present
    end

    it "denies access to users without read permission" do
      board = Fabricate(:boards_board, name: "Secret", slug: "secret", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      board.columns.create!(title: "Col", position: 0)

      sign_in(outsider)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(403)
    end

    it "reports public_read based on the anonymous group" do
      public_board = Fabricate(:boards_board, name: "Public", slug: "public", created_by: admin)
      Fabricate(
        :access_control_list,
        target: public_board,
        permission: "view",
        allowed_group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
      )
      public_board.columns.create!(title: "Col", position: 0)

      restricted_board =
        Fabricate(:boards_board, name: "Restricted", slug: "restricted", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: restricted_board,
        permission: "view",
        groups: [read_group],
      )
      restricted_board.columns.create!(title: "Col", position: 0)

      sign_in(admin)

      get "/boards/api/boards/#{public_board.id}.json"
      expect(response.parsed_body["board"]["anonymous_can_read"]).to be_truthy

      get "/boards/api/boards/#{restricted_board.id}.json"
      expect(response.parsed_body["board"]["anonymous_can_read"]).to be_falsey
    end
  end

  describe "#create" do
    it "rejects permission lists over the limit without creating a board" do
      sign_in(manager)
      entries = Array.new(3) { { type: "group", id: read_group.id, permission: "view" } }

      stub_const(AccessControlList, :MAX_ENTRIES, 2) do
        expect do
          post "/boards/api/boards.json",
               params: {
                 board: {
                   name: "Board",
                   acl: entries,
                 },
               },
               as: :json
        end.not_to change { [Boards::Board.count, AccessControlList.count] }
      end

      expect(response.status).to eq(400)
    end

    it "saves the description and returns it cooked" do
      sign_in(manager)

      post "/boards/api/boards.json",
           params: {
             board: {
               name: "Described board",
               description_raw: "Read [the docs](https://example.com)",
             },
           }

      expect(response.status).to eq(201)
      expect(response.parsed_body["board"]["description_raw"]).to eq(
        "Read [the docs](https://example.com)",
      )
      link =
        Nokogiri::HTML5.fragment(response.parsed_body["board"]["description_cooked"]).at_css("a")
      expect(link["href"]).to eq("https://example.com")
      expect(link.text).to eq("the docs")
    end

    it "accepts all supported ACL permissions and retains mandatory admin access" do
      sign_in(manager)

      post "/boards/api/boards.json",
           params: {
             board: {
               name: "Permission board",
               slug: "permission-board",
               acl: [
                 { type: "group", id: read_group.id, permission: "view" },
                 { type: "group", id: write_group.id, permission: "edit" },
                 { type: "group", id: manage_group.id, permission: "manage" },
               ],
             },
           }

      expect(response.status).to eq(201)
      board = Boards::Board.find(response.parsed_body["board"]["id"])
      expect(
        AccessControlList.where(target: board).pluck(:permission, :allowed_group_ids),
      ).to contain_exactly(
        ["view", [read_group.id]],
        ["edit", [write_group.id]],
        ["manage", [manage_group.id, Group::AUTO_GROUPS[:admins]]],
        ["owner", []],
      )
      expect(
        AccessControlList.find_by!(target: board, permission: "owner").allowed_user_ids,
      ).to contain_exactly(manager.id)
    end

    it "rejects initial co-owner ids from a non-admin" do
      sign_in(manager)

      expect do
        post "/boards/api/boards.json",
             params: {
               board: {
                 name: "Co-owned board",
                 slug: "co-owned-board",
                 owner_user_ids: [outsider.id],
               },
             }
      end.not_to change { Boards::Board.count }

      expect(response.status).to eq(422)
      expect(response.parsed_body["failed"]).to eq("FAILED")
    end

    it "rejects an invalid permission name without creating a board, columns, or ACLs" do
      sign_in(manager)

      expect do
        post "/boards/api/boards.json",
             params: {
               board: {
                 name: "Invalid permissions",
                 slug: "invalid-permissions",
                 columns: [{ title: "Backlog" }],
                 acl: [
                   { type: "group", id: read_group.id, permission: "view" },
                   { type: "group", id: manage_group.id, permission: "bogus" },
                 ],
               },
             }
      end.not_to change {
        [
          Boards::Board.count,
          Boards::Column.count,
          AccessControlList.count,
          Boards::BoardHistory.count,
        ]
      }

      expect(response.status).to eq(422)
      expect(response.parsed_body["failed"]).to eq("FAILED")
    end

    it "rejects an ACL payload that assigns ownership to another user" do
      sign_in(manager)

      expect do
        post "/boards/api/boards.json",
             params: {
               board: {
                 name: "Spoofed owner",
                 slug: "spoofed-owner",
                 acl: [{ type: "user", id: outsider.id, permission: "owner" }],
               },
             }
      end.not_to change {
        [Boards::Board.count, AccessControlList.count, Boards::BoardHistory.count]
      }

      expect(response.status).to eq(422)
      expect(response.parsed_body["failed"]).to eq("FAILED")
    end

    it "creates a board for users in the manage group" do
      sign_in(manager)

      post "/boards/api/boards.json",
           params: {
             board: {
               name: "Engineering",
               slug: "engineering",
               columns: [{ title: "Backlog" }, { title: "In Progress" }],
             },
           }

      expect(response.status).to eq(201)
      board = Boards::Board.find_by(slug: "engineering")
      expect(board).to be_present
      expect(board.columns.count).to eq(2)
      expect(board.columns.order(:position).pluck(:title)).to eq(["Backlog", "In Progress"])
    end

    it "creates a board for admin users" do
      sign_in(admin)

      post "/boards/api/boards.json",
           params: {
             board: {
               name: "Admin Board",
               slug: "admin-board",
             },
           }

      expect(response.status).to eq(201)
    end

    it "rejects users not in the manage group" do
      sign_in(outsider)

      post "/boards/api/boards.json", params: { board: { name: "Nope", slug: "nope" } }

      expect(response.status).to eq(403)
      expect(response.parsed_body["errors"]).to eq([I18n.t("boards.errors.board_create_forbidden")])
    end

    it "returns the creation policy's custom failure reason" do
      sign_in(manager)
      reason = "The account has reached its board limit."
      Boards::Policy::CanCreateBoard.any_instance.stubs(:call).returns(false)
      Boards::Policy::CanCreateBoard.any_instance.stubs(:reason).returns(reason)

      expect do
        post "/boards/api/boards.json", params: { board: { name: "Nope", slug: "nope" } }
      end.not_to change { Boards::Board.count }

      expect(response.status).to eq(403)
      expect(response.parsed_body["errors"]).to eq([reason])
      expect(response.parsed_body["skip_error_prefix"]).to eq(true)
    end
  end

  describe "#update" do
    fab!(:acl_board) do
      Fabricate(:boards_board, created_by: admin, additional_manage_groups: [manage_group])
    end

    it "rejects owner lists over the limit without changing board permissions" do
      sign_in(admin)
      previous_acls = AccessControlList.where(target: acl_board).order(:id).map(&:attributes)

      stub_const(AccessControlList, :MAX_OWNERS, 1) do
        put "/boards/api/boards/#{acl_board.id}.json",
            params: {
              board: {
                owner_user_ids: [admin.id, outsider.id],
              },
            },
            as: :json
      end

      expect(response.status).to eq(400)
      expect(AccessControlList.where(target: acl_board).order(:id).map(&:attributes)).to eq(
        previous_acls,
      )
    end

    it "saves settings with the replacement owner after the previous owner is deleted" do
      departing_owner = Fabricate(:user)
      board = Fabricate(:boards_board, created_by: departing_owner)
      UserDestroyer.new(admin).destroy(departing_owner)
      sign_in(admin)

      put "/boards/api/boards/#{board.id}.json",
          params: {
            board: {
              name: "Reassigned board",
              owner_user_ids: [admin.id],
            },
          }

      expect(response.status).to eq(200)
      expect(board.reload.name).to eq("Reassigned board")
      expect(response.parsed_body["board"]["owners"].pluck("id")).to eq([admin.id])
    end

    it "accepts all supported ACL permissions and retains mandatory admin access" do
      sign_in(manager)

      put "/boards/api/boards/#{acl_board.id}.json",
          params: {
            board: {
              acl: [
                { type: "group", id: read_group.id, permission: "view" },
                { type: "group", id: write_group.id, permission: "edit" },
                { type: "group", id: manage_group.id, permission: "manage" },
              ],
            },
          }

      expect(response.status).to eq(200)
      expect(
        AccessControlList.where(target: acl_board).pluck(:permission, :allowed_group_ids),
      ).to contain_exactly(
        ["view", [read_group.id]],
        ["edit", [write_group.id]],
        ["manage", [manage_group.id, Group::AUTO_GROUPS[:admins]]],
        ["owner", []],
      )
      expect(
        AccessControlList.find_by!(target: acl_board, permission: "owner").allowed_user_ids,
      ).to contain_exactly(admin.id)
    end

    it "rejects an invalid permission name and preserves the board and its existing ACLs" do
      sign_in(manager)
      previous_attributes = acl_board.attributes
      previous_acls = AccessControlList.where(target: acl_board).order(:id).map(&:attributes)

      expect do
        put "/boards/api/boards/#{acl_board.id}.json",
            params: {
              board: {
                name: "Invalid update",
                acl: [
                  { type: "group", id: read_group.id, permission: "view" },
                  { type: "group", id: manage_group.id, permission: "bogus" },
                ],
              },
            }
      end.not_to change { Boards::BoardHistory.count }

      expect(response.status).to eq(422)
      expect(response.parsed_body["failed"]).to eq("FAILED")
      expect(acl_board.reload.attributes).to eq(previous_attributes)
      expect(AccessControlList.where(target: acl_board).order(:id).map(&:attributes)).to eq(
        previous_acls,
      )
    end

    it "rejects an ACL payload that replaces the existing owner" do
      sign_in(manager)
      previous_acls = AccessControlList.where(target: acl_board).order(:id).map(&:attributes)

      expect do
        put "/boards/api/boards/#{acl_board.id}.json",
            params: {
              board: {
                acl: [
                  { type: "group", id: manage_group.id, permission: "manage" },
                  { type: "user", id: outsider.id, permission: "owner" },
                ],
              },
            }
      end.not_to change { Boards::BoardHistory.count }

      expect(response.status).to eq(422)
      expect(response.parsed_body["failed"]).to eq("FAILED")
      expect(AccessControlList.where(target: acl_board).order(:id).map(&:attributes)).to eq(
        previous_acls,
      )
      expect(acl_board.reload.created_by_id).to eq(admin.id)
    end

    it "allows an owner to remove themselves when another owner remains" do
      board = Fabricate(:boards_board, created_by: manager)
      AccessControlList.find_by!(target: board, permission: "owner").update!(
        allowed_user_ids: [manager.id, outsider.id],
      )
      sign_in(manager)

      put "/boards/api/boards/#{board.id}.json",
          params: {
            board: {
              owner_user_ids: [outsider.id],
            },
          }

      expect(response.status).to eq(200)
      expect(AccessControlList.find_by!(target: board, permission: "owner").allowed_user_ids).to eq(
        [outsider.id],
      )
    end

    it "rejects owner changes from a board manager who is not an owner" do
      sign_in(manager)
      previous_acls = AccessControlList.where(target: acl_board).order(:id).map(&:attributes)

      put "/boards/api/boards/#{acl_board.id}.json",
          params: {
            board: {
              owner_user_ids: [admin.id, outsider.id],
            },
          }

      expect(response.status).to eq(422)
      expect(AccessControlList.where(target: acl_board).order(:id).map(&:attributes)).to eq(
        previous_acls,
      )
    end

    it "updates board attributes for users in the manage group" do
      board =
        Fabricate(
          :boards_board,
          name: "Old Name",
          slug: "old-name",
          created_by: admin,
          additional_manage_groups: [manage_group],
        )
      board.columns.create!(title: "Col", position: 0)

      sign_in(manager)

      put "/boards/api/boards/#{board.id}.json",
          params: {
            board: {
              name: "New Name",
              show_tags: true,
              columns: [{ id: board.columns.first.id, title: "Renamed" }],
            },
          }

      expect(response.status).to eq(200)
      board.reload
      expect(board.name).to eq("New Name")
      expect(board.show_tags).to eq(true)
      expect(board.columns.first.title).to eq("Col")
    end

    it "does not update columns when a columns payload is submitted" do
      board =
        Fabricate(
          :boards_board,
          name: "Column Payload",
          slug: "column-payload",
          created_by: admin,
          additional_manage_groups: [manage_group],
        )
      column = board.columns.create!(title: "Col", position: 0)

      sign_in(manager)

      put "/boards/api/boards/#{board.id}.json",
          params: {
            board: {
              name: "Updated",
              columns: [{ id: column.id, title: "Renamed", default_sort: "recency" }],
            },
          }

      expect(response.status).to eq(200)
      expect(column.reload).to have_attributes(title: "Col", default_sort: "priority")
    end

    it "rejects users not in the manage group" do
      board = Fabricate(:boards_board, name: "Protected", slug: "protected", created_by: admin)
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "edit",
        groups: [write_group],
      )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}.json", params: { board: { name: "Hacked" } }

      expect(response.status).to eq(403)
    end

    context "when the constraints exclude a card that the user cannot see" do
      subject(:update_response) do
        put "/boards/api/boards/#{board.id}.json",
            params: {
              board: {
                category_ids: [category.id],
              },
            }
        response.parsed_body
      end

      fab!(:board) do
        Fabricate(:boards_board, created_by: admin, additional_manage_groups: [manage_group])
      end
      fab!(:column) { Fabricate(:boards_column, board:) }
      fab!(:hidden_card) do
        Fabricate(
          :boards_topic_card,
          board:,
          column:,
          topic:
            Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group))),
        )
      end

      before { sign_in(manager) }

      context "when the constraints exclude a visible card too" do
        fab!(:visible_card) do
          Fabricate(:boards_topic_card, board:, column:, topic: Fabricate(:topic))
        end

        it "returns the count of the visible cards" do
          expect(update_response["cards_removed_count"]).to eq(1)
        end
      end

      it "returns no count" do
        expect(update_response.keys).to contain_exactly("board")
      end
    end
  end

  describe "POST /boards/api/boards/:id/constraint-preview" do
    subject(:preview) do
      post "/boards/api/boards/#{board.id}/constraint-preview.json", params: constraints
      response
    end

    fab!(:other_category, :category)
    fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
    fab!(:public_tag, :tag)
    fab!(:staff_tag, :tag)
    fab!(:board) do
      Fabricate(:boards_board, created_by: admin, additional_manage_groups: [manage_group])
    end
    fab!(:column) { Fabricate(:boards_column, board:) }
    fab!(:matching_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, category:, tags: [public_tag]),
      )
    end
    fab!(:visible_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, category: other_category),
      )
    end
    fab!(:hidden_card) do
      Fabricate(
        :boards_topic_card,
        board:,
        column:,
        topic: Fabricate(:topic, category: private_category, tags: [staff_tag]),
      )
    end

    let(:constraints) { { category_ids: [category.id] } }
    let(:cards_to_remove) { preview.parsed_body["cards_to_remove"] }

    before { Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [staff_tag]) }

    context "when the user cannot manage the board" do
      before { sign_in(writer) }

      it "denies access" do
        expect(preview).to have_http_status(:forbidden)
      end
    end

    context "when the user can see all cards of the board" do
      before { sign_in(admin) }

      it "counts all cards that the constraints exclude" do
        expect(cards_to_remove).to eq(2)
      end
    end

    context "when the user cannot see a card of the board" do
      before { sign_in(manager) }

      context "when the constraints have a category that the user cannot see" do
        let(:constraints) { { category_ids: [private_category.id] } }

        it "counts the visible cards" do
          expect(cards_to_remove).to eq(2)
        end
      end

      context "when the constraints have a tag that the user can see" do
        let(:constraints) { { tag_names: [public_tag.name] } }

        it "counts the visible cards without the tag" do
          expect(cards_to_remove).to eq(1)
        end
      end

      context "when the constraints have a tag that the user cannot see" do
        let(:constraints) { { tag_names: [staff_tag.name] } }

        it "ignores the tag" do
          expect(cards_to_remove).to eq(0)
        end
      end

      it "counts only the visible cards that the constraints exclude" do
        expect(cards_to_remove).to eq(1)
      end
    end
  end

  describe "POST /boards/api/boards/:id/move-column" do
    fab!(:sales_tag, :tag) { Fabricate(:tag, name: "sales") }
    fab!(:board_mc) do
      board =
        Fabricate(
          :boards_board,
          name: "Move Col",
          slug: "move-col",
          tag_ids: [sales_tag.id],
          created_by: admin,
          additional_manage_groups: [manage_group],
        )
      board
    end
    fab!(:col_a) { board_mc.columns.create!(title: "A", position: 0) }
    fab!(:col_b) { board_mc.columns.create!(title: "B", position: 1) }
    fab!(:col_c) { board_mc.columns.create!(title: "C", position: 2) }

    before { manage_group.add(admin) }

    it "swaps column positions and returns the new order" do
      sign_in(admin)

      post "/boards/api/boards/#{board_mc.id}/move-column.json",
           params: {
             column_id: col_b.id,
             direction: 1,
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["column_order"]).to eq([col_a.id, col_c.id, col_b.id])
      expect(col_b.reload.position).to eq(2)
      expect(col_c.reload.position).to eq(1)
    end

    it "returns 403 for non-manager users" do
      sign_in(outsider)

      post "/boards/api/boards/#{board_mc.id}/move-column.json",
           params: {
             column_id: col_b.id,
             direction: 1,
           }

      expect(response.status).to eq(403)
    end

    it "returns 403 for anonymous users" do
      post "/boards/api/boards/#{board_mc.id}/move-column.json",
           params: {
             column_id: col_b.id,
             direction: 1,
           }

      expect(response.status).to eq(403)
    end

    it "returns 404 for a nonexistent board" do
      sign_in(admin)

      post "/boards/api/boards/0/move-column.json", params: { column_id: col_b.id, direction: 1 }

      expect(response.status).to eq(404)
    end

    it "returns 404 for a nonexistent column" do
      sign_in(admin)

      post "/boards/api/boards/#{board_mc.id}/move-column.json",
           params: {
             column_id: 0,
             direction: 1,
           }

      expect(response.status).to eq(404)
    end

    it "returns 400 for an invalid direction" do
      sign_in(admin)

      post "/boards/api/boards/#{board_mc.id}/move-column.json",
           params: {
             column_id: col_b.id,
             direction: 5,
           }

      expect(response.status).to eq(400)
    end

    it "returns 422 when moving past the boundary" do
      sign_in(admin)

      post "/boards/api/boards/#{board_mc.id}/move-column.json",
           params: {
             column_id: col_c.id,
             direction: 1,
           }

      expect(response.status).to eq(422)
    end
  end

  describe "DELETE /boards/api/boards/:id" do
    it "deletes a board for users in the manage group" do
      board =
        Fabricate(
          :boards_board,
          name: "Deletable",
          slug: "deletable",
          created_by: admin,
          additional_manage_groups: [manage_group],
        )

      sign_in(manager)

      expect { delete "/boards/api/boards/#{board.id}.json" }.to change { Boards::Board.count }.by(
        -1,
      )

      expect(response.status).to eq(204)
    end

    it "notifies the pre-deletion audience after commit" do
      board = Fabricate(:boards_board, created_by: admin, additional_manage_groups: [manage_group])
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      sign_in(manager)

      messages =
        MessageBus.track_publish("/boards/#{board.id}") do
          Boards::Board.transaction(requires_new: true) do
            delete "/boards/api/boards/#{board.id}.json"
            expect(response.status).to eq(204)
            expect(Boards::Board.exists?(board.id)).to be(false)
          end
        end

      expect(messages).to contain_exactly(
        have_attributes(
          data: include(type: "board_updated"),
          group_ids: contain_exactly(Group::AUTO_GROUPS[:admins], manage_group.id, read_group.id),
          user_ids: [admin.id],
        ),
      )
    end

    it "discards the deletion update on outer rollback" do
      board = Fabricate(:boards_board, created_by: admin, additional_manage_groups: [manage_group])
      sign_in(manager)

      messages =
        MessageBus.track_publish("/boards/#{board.id}") do
          Boards::Board.transaction(requires_new: true) do
            delete "/boards/api/boards/#{board.id}.json"
            expect(response.status).to eq(204)
            raise ActiveRecord::Rollback
          end
        end

      expect(Boards::Board.exists?(board.id)).to be(true)
      expect(messages).to be_empty
    end

    it "rejects users not in the manage group" do
      board = Fabricate(:boards_board, name: "Protected", slug: "protected", created_by: admin)

      sign_in(outsider)

      delete "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(403)
    end
  end

  describe "#archive" do
    fab!(:board) { Fabricate(:boards_board, additional_manage_groups: [manage_group]) }

    it "returns archived state for a manager outside the global management group" do
      SiteSetting.boards_manage_board_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      sign_in(manager)

      post "/boards/api/boards/#{board.id}/archive.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["board"]).to include(
        "archived" => true,
        "can_unarchive" => true,
        "can_manage" => false,
      )
    end

    it "rejects an authenticated user without Manage permission" do
      sign_in(outsider)

      post "/boards/api/boards/#{board.id}/archive.json"

      expect(response.status).to eq(403)
      expect(board.reload).not_to be_archived
    end

    it "returns not found for an absent board" do
      sign_in(manager)

      post "/boards/api/boards/0/archive.json"

      expect(response.status).to eq(404)
    end
  end

  describe "#unarchive" do
    fab!(:board) do
      Fabricate(
        :boards_board,
        slug: "archived-board",
        archived: true,
        original_slug: "roadmap",
        additional_manage_groups: [manage_group],
      )
    end

    it "returns restored state after accepting a replacement slug" do
      Fabricate(:boards_board, slug: "roadmap")
      sign_in(manager)

      post "/boards/api/boards/#{board.id}/unarchive.json", params: { slug: "restored-roadmap" }

      expect(response.status).to eq(200)
      expect(response.parsed_body["board"]).to include(
        "archived" => false,
        "slug" => "restored-roadmap",
      )
    end

    it "returns validation errors when the old slug has been claimed" do
      Fabricate(:boards_board, slug: "roadmap")
      sign_in(manager)

      post "/boards/api/boards/#{board.id}/unarchive.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to be_present
      expect(board.reload).to be_archived
    end

    it "rejects unarchiving without Manage permission" do
      sign_in(outsider)

      post "/boards/api/boards/#{board.id}/unarchive.json"

      expect(response.status).to eq(403)
      expect(board.reload).to be_archived
    end
  end

  describe "archive visibility across board listings" do
    fab!(:open_board, :boards_board)
    fab!(:archived_board) { Fabricate(:boards_board, slug: "archived-board", archived: true) }

    it "includes archived boards in the index but excludes them from available boards" do
      sign_in(admin)

      get "/boards/api/boards.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["boards"].map { |board| board["id"] }).to contain_exactly(
        open_board.id,
        archived_board.id,
      )

      get "/boards/api/boards/available.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["boards"].map { |board| board["id"] }).to eq([open_board.id])
    end
  end

  describe "archived board mutation protection" do
    fab!(:board) { Fabricate(:boards_board, slug: "archived-board", archived: true) }
    fab!(:column) { Fabricate(:boards_column, board:) }
    fab!(:card) { Fabricate(:boards_card, board:, column:) }

    it "rejects board edits, deletion, and column reordering even for an administrator" do
      sign_in(admin)

      put "/boards/api/boards/#{board.id}.json", params: { board: { name: "Changed" } }
      expect(response.status).to eq(403)

      post "/boards/api/boards/#{board.id}/move-column.json",
           params: {
             column_id: column.id,
             direction: 1,
           }
      expect(response.status).to eq(403)

      delete "/boards/api/boards/#{board.id}.json"
      expect(response.status).to eq(403)
      expect(board.reload).to be_archived
    end
  end

  describe "repeated archival" do
    it "restores the current slug across multiple archive cycles" do
      board = Fabricate(:boards_board, slug: "roadmap")
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/archive.json"
      expect(response.status).to eq(200)
      Fabricate(:boards_board, slug: "roadmap")
      post "/boards/api/boards/#{board.id}/unarchive.json", params: { slug: "new-roadmap" }
      expect(response.status).to eq(200)
      post "/boards/api/boards/#{board.id}/archive.json"
      expect(response.status).to eq(200)
      post "/boards/api/boards/#{board.id}/unarchive.json"
      expect(response.status).to eq(200)

      expect(response.parsed_body["board"]).to include("slug" => "new-roadmap", "archived" => false)
      expect(board.history.order(:id).pluck(:action)).to eq(
        %w[board_archived board_unarchived board_archived board_unarchived],
      )
    end
  end

  describe "labels" do
    fab!(:board) do
      Fabricate(:boards_board, created_by: admin, additional_manage_groups: [manage_group])
    end
    fab!(:urgent) { Fabricate(:tag, name: "urgent") }
    fab!(:blocked) { Fabricate(:tag, name: "blocked") }

    before do
      SiteSetting.tagging_enabled = true
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "view",
        groups: [read_group],
      )
      Fabricate(
        :access_control_list_with_groups,
        target: board,
        permission: "edit",
        groups: [write_group],
      )
    end

    def put_labels(labels)
      put "/boards/api/boards/#{board.id}.json", params: { board: { labels: } }, as: :json
    end

    def stored_label(tag, color: "94C748", text: nil)
      { "tag_id" => tag.id, "color" => color, "text" => text }
    end

    def fetched_labels
      get "/boards/api/boards/#{board.id}.json"
      response.parsed_body["board"]["labels"]
    end

    it "saves labels in order and returns them with their tag names" do
      sign_in(manager)

      put_labels(
        [
          { tag_id: blocked.id, color: "FCA700", text: "Waiting" },
          { tag_id: urgent.id, color: "#F87168", text: "  " },
        ],
      )

      expected = [
        {
          "tag_id" => blocked.id,
          "tag_name" => "blocked",
          "color" => "FCA700",
          "text" => "Waiting",
        },
        { "tag_id" => urgent.id, "tag_name" => "urgent", "color" => "F87168", "text" => nil },
      ]
      expect(response.status).to eq(200)
      expect(response.parsed_body["board"]["labels"]).to eq(expected)
      expect(fetched_labels).to eq(expected)
    end

    it "clears labels with an empty list and keeps them when the key is missing" do
      board.update!(labels: [stored_label(urgent)])
      sign_in(manager)

      put "/boards/api/boards/#{board.id}.json", params: { board: { name: "Renamed" } }, as: :json
      expect(response.status).to eq(200)
      expect(board.reload.labels).to eq([stored_label(urgent)])

      put_labels([])
      expect(response.status).to eq(200)
      expect(board.reload.labels).to eq([])
    end

    it "stores a synonym as its target tag" do
      synonym = Fabricate(:tag, name: "asap", target_tag: urgent)
      sign_in(manager)

      put_labels([{ tag_id: synonym.id, color: "94C748", text: "" }])

      expect(response.status).to eq(200)
      expect(board.reload.labels).to eq([stored_label(urgent)])
    end

    it "ignores rows whose tag is unknown or blank" do
      sign_in(manager)

      put_labels(
        [
          { tag_id: Tag.maximum(:id) + 1, color: "94C748", text: "" },
          { tag_id: nil, color: "94C748", text: "" },
          { tag_id: "", color: "94C748", text: "" },
          { color: "94C748", text: "" },
          { tag_id: urgent.id, color: "94C748", text: "" },
        ],
      )

      expect(response.status).to eq(200)
      expect(board.reload.labels).to eq([stored_label(urgent)])
    end

    it "rejects more labels than the limit" do
      board.update!(labels: [stored_label(urgent)])
      sign_in(manager)
      many_tags = Fabricate.times(Boards::Board::MAX_LABELS + 1, :tag)

      put_labels(many_tags.map { |tag| { tag_id: tag.id, color: "94C748", text: "" } })

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"].join).to include(
        I18n.t("boards.errors.too_many_labels", max: Boards::Board::MAX_LABELS),
      )
      expect(board.reload.labels).to eq([stored_label(urgent)])
    end

    it "accepts an index-keyed hash in index order" do
      sign_in(manager)

      put_labels(
        {
          "10" => {
            tag_id: urgent.id,
            color: "94C748",
            text: "",
          },
          "2" => {
            tag_id: blocked.id,
            color: "94C748",
            text: "",
          },
        },
      )

      expect(response.status).to eq(200)
      expect(board.reload.labels).to eq([stored_label(blocked), stored_label(urgent)])
    end

    it "rejects malformed labels without changing the stored ones" do
      board.update!(labels: [stored_label(urgent)])
      sign_in(manager)

      [
        "urgent",
        nil,
        {},
        { tag_id: blocked.id, color: "94C748", text: "" },
        { "0" => "urgent" },
        %w[urgent blocked],
        [{ tag_id: blocked.id, color: "94C748", text: "" }, "urgent"],
      ].each do |labels|
        put_labels(labels)

        expect(response.status).to eq(400), "expected a 400 for #{labels.inspect}"
        expect(board.reload.labels).to eq([stored_label(urgent)])
      end
    end

    it "rejects invalid labels with the validation message" do
      sign_in(manager)

      {
        [{ tag_id: urgent.id, color: "red", text: "" }] =>
          I18n.t("boards.errors.invalid_label_color"),
        [
          { tag_id: urgent.id, color: "94C748", text: "" },
          { tag_id: urgent.id, color: "FCA700", text: "" },
        ] =>
          I18n.t("boards.errors.duplicate_label_tag"),
        [{ tag_id: urgent.id, color: "94C748", text: "a" * 31 }] =>
          I18n.t("boards.errors.label_text_too_long", count: Boards::Board::MAX_LABEL_TEXT_LENGTH),
      }.each do |labels, message|
        put_labels(labels)

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(message)
        expect(board.reload.labels).to eq([])
      end
    end

    it "rejects readers and writers" do
      [reader, writer].each do |user|
        sign_in(user)

        put_labels([{ tag_id: urgent.id, color: "94C748", text: "" }])

        expect(response.status).to eq(403)
      end
      expect(board.reload.labels).to eq([])
    end

    context "with a label on a tag hidden from non-staff" do
      fab!(:secret) { Fabricate(:tag, name: "secret") }

      before do
        create_hidden_tags(["secret"])
        board.update!(labels: [stored_label(secret, text: "Classified"), stored_label(urgent)])
      end

      it "leaves the hidden label out for a reader" do
        sign_in(reader)

        expect(fetched_labels.pluck("tag_name")).to eq(["urgent"])
      end

      it "keeps the hidden label's position when a manager who can't see it saves" do
        sign_in(manager)

        put_labels([{ tag_id: blocked.id, color: "FCA700", text: "" }])

        expect(response.status).to eq(200)
        expect(response.parsed_body["board"]["labels"].pluck("tag_name")).to eq(["blocked"])
        expect(board.reload.labels).to eq(
          [stored_label(secret, text: "Classified"), stored_label(blocked, color: "FCA700")],
        )
      end

      it "puts the hidden label at the end when the list is now shorter than its position" do
        board.update!(labels: [stored_label(urgent), stored_label(blocked), stored_label(secret)])
        sign_in(manager)

        put_labels([{ tag_id: blocked.id, color: "94C748", text: "" }])

        expect(response.status).to eq(200)
        expect(board.reload.labels).to eq([stored_label(blocked), stored_label(secret)])
      end

      it "ignores a submitted hidden tag without revealing it" do
        board.update!(labels: [])
        sign_in(manager)

        put_labels(
          [
            { tag_id: secret.id, color: "94C748", text: "" },
            { tag_id: urgent.id, color: "94C748", text: "" },
          ],
        )

        expect(response.status).to eq(200)
        expect(response.parsed_body["board"]["labels"].pluck("tag_name")).to eq(["urgent"])
        expect(board.reload.labels).to eq([stored_label(urgent)])
      end
    end

    context "when a labelled tag is deleted" do
      before do
        board.update!(labels: [stored_label(urgent), stored_label(blocked)])
        urgent.destroy!
        sign_in(manager)
      end

      it "leaves the label out" do
        expect(fetched_labels.pluck("tag_name")).to eq(["blocked"])
      end

      it "drops the stored label when labels are saved" do
        put_labels([{ tag_id: blocked.id, color: "FCA700", text: "" }])

        expect(response.status).to eq(200)
        expect(board.reload.labels).to eq([stored_label(blocked, color: "FCA700")])
      end

      it "still renames and archives the board" do
        put "/boards/api/boards/#{board.id}.json", params: { board: { name: "Renamed" } }, as: :json
        expect(response.status).to eq(200)

        post "/boards/api/boards/#{board.id}/archive.json"
        expect(response.status).to eq(200)
        expect(board.reload).to be_archived
      end
    end

    it "returns no labels when tagging is disabled" do
      board.update!(labels: [stored_label(urgent)])
      SiteSetting.tagging_enabled = false
      sign_in(manager)

      expect(fetched_labels).to eq([])
    end

    it "creates a board with labels" do
      sign_in(manager)

      post "/boards/api/boards.json",
           params: {
             board: {
               name: "Labelled",
               labels: [{ tag_id: urgent.id, color: "F87168", text: "Hot" }],
             },
           },
           as: :json

      expect(response.status).to eq(201)
      expect(response.parsed_body["board"]["labels"]).to eq(
        [{ "tag_id" => urgent.id, "tag_name" => "urgent", "color" => "F87168", "text" => "Hot" }],
      )
    end
  end
end
