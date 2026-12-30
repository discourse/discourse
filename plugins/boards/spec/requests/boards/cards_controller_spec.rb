# frozen_string_literal: true

RSpec.describe Boards::Api::CardsController do
  fab!(:admin)
  fab!(:writer, :user)
  fab!(:reader, :user)
  fab!(:outsider, :user)
  fab!(:write_group, :group)
  fab!(:read_group, :group)
  fab!(:category) { Fabricate(:category, name: "Todo") }
  fab!(:topic) { Fabricate(:topic, category: category, user: writer) }
  fab!(:urgent_tag, :tag) { Fabricate(:tag, name: "urgent") }

  fab!(:board) do
    board = Boards::Board.create!(name: "Test Board", slug: "test-board", created_by_id: admin.id)
    Fabricate(
      :access_control_list_with_groups,
      target: board,
      permission: "edit",
      groups: [write_group],
    )
    Fabricate(
      :access_control_list_with_groups,
      target: board,
      permission: "view",
      groups: [read_group],
    )
    board
  end
  fab!(:col_todo) { board.columns.create!(title: "To Do", position: 0) }
  fab!(:done_tag, :tag) { Fabricate(:tag, name: "done") }
  fab!(:col_done) { board.columns.create!(title: "Done", position: 1, tag_id: done_tag.id) }
  fab!(:col_recent) { board.columns.create!(title: "Recent", position: 2, default_sort: "recency") }

  before do
    enable_current_plugin
    write_group.add(writer)
    write_group.add(admin)
    read_group.add(reader)
  end

  describe "#show" do
    fab!(:card) { Fabricate(:boards_card, board:, column: col_todo, notes: "Some **bold** notes") }

    it "returns the card with cooked notes to a board reader" do
      sign_in(reader)

      get "/boards/api/boards/#{board.id}/cards/#{card.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["card"]).to include(
        "id" => card.id,
        "notes" => "Some **bold** notes",
        "cooked_notes" => "<p>Some <strong>bold</strong> notes</p>",
        "has_attachments" => false,
      )
    end

    it "returns the card to anonymous users when the board is publicly readable" do
      public_board = Fabricate(:boards_board, created_by: admin)
      Fabricate(
        :access_control_list,
        target: public_board,
        permission: "view",
        allowed_group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
      )
      public_card = Fabricate(:boards_card, board: public_board, notes: "Public **notes**")

      get "/boards/api/boards/#{public_board.id}/cards/#{public_card.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["card"]).to include(
        "id" => public_card.id,
        "cooked_notes" => "<p>Public <strong>notes</strong></p>",
      )
    end

    it "returns 403 to a signed-in user without read access" do
      sign_in(outsider)

      get "/boards/api/boards/#{board.id}/cards/#{card.id}.json"

      expect(response.status).to eq(403)
      expect(response.body).not_to include(card.notes)
    end

    it "returns 403 to anonymous users when the board is not publicly readable" do
      get "/boards/api/boards/#{board.id}/cards/#{card.id}.json"

      expect(response.status).to eq(403)
      expect(response.body).not_to include(card.notes)
    end

    it "returns 404 for topic cards" do
      topic_card = Fabricate(:boards_topic_card, board:, column: col_todo)
      sign_in(reader)

      get "/boards/api/boards/#{board.id}/cards/#{topic_card.id}.json"

      expect(response.status).to eq(404)
      expect(response.body).not_to include("topic_id")
    end

    it "returns 404 when the card belongs to another board" do
      other_card = Fabricate(:boards_card, notes: "Other board notes")
      sign_in(reader)

      get "/boards/api/boards/#{board.id}/cards/#{other_card.id}.json"

      expect(response.status).to eq(404)
      expect(response.body).not_to include(other_card.notes)
    end
  end

  describe "#attachment" do
    fab!(:card) { Fabricate(:boards_card, board:, column: col_todo) }
    fab!(:upload)
    fab!(:attachment) { Fabricate(:upload_reference, target: card, upload:) }

    it "lets a board reader open a card image" do
      sign_in(reader)

      get "/boards/api/boards/#{board.id}/cards/#{card.id}/attachments/#{upload.id}"

      expect(response).to redirect_to(upload.short_path)
    end

    it "lets a board reader download an HEIC attachment" do
      heic = Fabricate(:upload, original_filename: "photo.heic", extension: "heic")
      Fabricate(:upload_reference, target: card, upload: heic)
      sign_in(reader)

      get "/boards/api/boards/#{board.id}/cards/#{card.id}/attachments/#{heic.id}"

      expect(response).to redirect_to("#{heic.short_path}?dl=1")
    end

    it "denies access to a user without board read permission" do
      sign_in(outsider)

      get "/boards/api/boards/#{board.id}/cards/#{card.id}/attachments/#{upload.id}"

      expect(response.status).to eq(403)
    end

    it "returns 404 for an upload attached to a different card" do
      other_card = Fabricate(:boards_card, board:, column: col_todo)
      sign_in(reader)

      get "/boards/api/boards/#{board.id}/cards/#{other_card.id}/attachments/#{upload.id}"

      expect(response.status).to eq(404)
    end
  end

  describe "POST /boards/api/boards/:board_id/cards" do
    it "creates a floater card" do
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "New task",
             },
           }

      expect(response.status).to eq(201)
      card = response.parsed_body["card"]
      expect(card["card_type"]).to eq("floater")
      expect(card["title"]).to eq("New task")
      expect(card["column_id"]).to eq(col_todo.id)
      expect(card["column_changed_at"]).to be_present
      expect(card["recency_at"]).to be_present
    end

    it "returns a floater's uploaded image to board readers reopening the card" do
      upload = Fabricate(:upload, user: writer)
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "With an image",
               attachment_upload_ids: [upload.id],
             },
           }

      expect(response.status).to eq(201)
      expect(response.parsed_body.dig("card", "has_attachments")).to eq(true)
      card_id = response.parsed_body.dig("card", "id")
      sign_in(reader)
      get "/boards/api/boards/#{board.id}/cards/#{card_id}.json"

      expect(response.parsed_body.dig("card", "attachments")).to contain_exactly(
        a_hash_including(
          "id" => upload.id,
          "original_filename" => upload.original_filename,
          "image" => true,
        ),
      )
      expect(response.parsed_body["card"]).not_to have_key("attachment_markdown")
    end

    it "enqueues notes processing when a floater is created with notes" do
      sign_in(writer)

      expect_enqueued_with(job: Jobs::Boards::ProcessCardNotes, args: { user_id: writer.id }) do
        post "/boards/api/boards/#{board.id}/cards.json",
             params: {
               card: {
                 column_id: col_todo.id,
                 title: "With notes",
                 notes: "https://example.com",
               },
             }
      end

      expect(response.status).to eq(201)
      expect(Boards::Card.find(response.parsed_body.dig("card", "id")).notes_author_id).to eq(
        writer.id,
      )
    end

    it "enqueues post-processing for a URL-only floater title" do
      url = "https://github.com/discourse/discourse/pull/42462"
      sign_in(writer)

      expect_enqueued_with(job: Jobs::Boards::CardPostProcess, args: { title: url }) do
        post "/boards/api/boards/#{board.id}/cards.json",
             params: {
               card: {
                 column_id: col_todo.id,
                 title: url,
               },
             }
      end

      expect(response.status).to eq(201)
      expect(response.parsed_body.dig("card", "inline_onebox_data")).to be_nil
    end

    it "creates a floater card with tag ids" do
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Tagged task",
               tag_ids: [urgent_tag.id],
             },
           }

      expect(response.status).to eq(201)
      card = response.parsed_body["card"]
      expect(card["tag_ids"]).to eq([urgent_tag.id])
      expect(card["tags"].pluck("name")).to eq([urgent_tag.name])
      expect(Boards::Card.find(card["id"]).tag_ids).to eq([urgent_tag.id])
    end

    it "rejects unknown floater card tag ids" do
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Bad tag",
               tag_ids: [urgent_tag.id + 1000],
             },
           }

      expect(response.status).to eq(400)
    end

    it "rejects hidden floater card tag ids" do
      hidden_tag = Fabricate(:tag, name: "staff-urgent")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Bad tag",
               tag_ids: [hidden_tag.id],
             },
           }

      expect(response.status).to eq(400)
      expect(Boards::Card.where(title: "Bad tag")).to be_empty
    end

    it "creates a topic card" do
      sign_in(writer)

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          post "/boards/api/boards/#{board.id}/cards.json",
               params: {
                 client_id: "test-client",
                 card: {
                   column_id: col_todo.id,
                   topic_id: topic.id,
                 },
               }
        end

      expect(response.status).to eq(201)
      card = response.parsed_body["card"]
      expect(card["card_type"]).to eq("topic")
      expect(card["topic_id"]).to eq(topic.id)
      expect(card["topic"]["title"]).to eq(topic.title)

      expect(messages.size).to eq(1)
      expect(messages.first.data).to eq(reload_topic: true, client_id: "test-client")
    end

    it "rejects attachments when creating a topic card" do
      upload = Fabricate(:upload, user: writer)
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: topic.id,
               attachment_upload_ids: [upload.id],
             },
           }

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to eq(
        [I18n.t("boards.errors.attachments_require_floater")],
      )
    end

    it "places a new topic card after the requested anchor in a priority column" do
      anchor = Fabricate(:boards_card, board:, column: col_todo, position: 0)
      following_card = Fabricate(:boards_card, board:, column: col_todo, position: 100)
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: topic.id,
               after_card_id: anchor.id,
             },
           }

      expect(response.status).to eq(201)
      card_id = response.parsed_body.dig("card", "id")
      expect(col_todo.cards.ordered.ids).to eq([anchor.id, card_id, following_card.id])
    end

    it "inserts a new topic card at the top of a recency column despite the anchor" do
      anchor = Fabricate(:boards_card, board:, column: col_recent, position: 0)
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_recent.id,
               topic_id: topic.id,
               after_card_id: anchor.id,
             },
           }

      expect(response.status).to eq(201)
      card_id = response.parsed_body.dig("card", "id")
      expect(col_recent.cards.ordered.ids).to eq([card_id, anchor.id])
    end

    it "does not expose an unlisted topic to a writer who cannot discover it" do
      unlisted_topic = Fabricate(:topic, category:, visible: false)
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: unlisted_topic.id,
             },
           }

      expect(response.status).to eq(404)
      expect(response.body).not_to include(unlisted_topic.title)
      expect(board.cards.where(topic: unlisted_topic)).to be_empty
    end

    it "rejects an untagged placement on a filtered board when a full tagged sibling owns the topic" do
      SiteSetting.tagging_enabled = true
      board.update!(category_ids: [category.id])
      Fabricate(:tag_group, parent_tag_id: done_tag.id, tags: [urgent_tag])
      older_topic =
        Fabricate(:topic, category:, tags: [urgent_tag, done_tag], bumped_at: 2.days.ago)
      newer_topic = Fabricate(:topic, category:, tags: [done_tag], bumped_at: 1.day.ago)
      sign_in(admin)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
        Boards::TopicSync.backfill_board(board)
        post "/boards/api/boards/#{board.id}/cards.json",
             params: {
               card: {
                 column_id: col_todo.id,
                 topic_id: older_topic.id,
               },
             }

        expect(response.status).to eq(400)
        expect(board.cards.where(topic: older_topic)).to be_empty
        expect(col_done.cards.pluck(:topic_id)).to eq([newer_topic.id])
      end
    end

    it "keeps the same untagged placement after backfill on an unfiltered board" do
      SiteSetting.tagging_enabled = true
      Fabricate(:tag_group, parent_tag_id: done_tag.id, tags: [urgent_tag])
      older_topic =
        Fabricate(:topic, category:, tags: [urgent_tag, done_tag], bumped_at: 2.days.ago)
      Fabricate(:topic, category:, tags: [done_tag], bumped_at: 1.day.ago)
      sign_in(admin)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
        post "/boards/api/boards/#{board.id}/cards.json",
             params: {
               card: {
                 column_id: col_todo.id,
                 topic_id: older_topic.id,
               },
             }

        expect(response.status).to eq(201)
        card_id = response.parsed_body.dig("card", "id")
        Boards::TopicSync.backfill_board(board)
        expect(col_todo.cards.where(topic: older_topic).ids).to eq([card_id])
      end
    end

    context "when the tagged column is full" do
      fab!(:retained_topic) { Fabricate(:topic, category:, bumped_at: 2.days.ago) }
      fab!(:retained_card) do
        Fabricate(:boards_topic_card, board:, column: col_done, topic: retained_topic)
      end

      before do
        SiteSetting.tagging_enabled = true
        board.update!(category_ids: [category.id])
        retained_topic.tags = [done_tag]
        sign_in(admin)
      end

      it "rejects adding an older topic and rolls back its tag change" do
        older_topic = Fabricate(:topic, category:, bumped_at: 3.days.ago)
        history = Boards::CardHistory.where(board:)
        history_count = history.count

        messages =
          MessageBus.track_publish("/boards/#{board.id}") do
            stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
              post "/boards/api/boards/#{board.id}/cards.json",
                   params: {
                     card: {
                       column_id: col_done.id,
                       topic_id: older_topic.id,
                     },
                   }
            end
          end

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t(
            "invalid_params",
            message: I18n.t("boards.errors.topic_outside_column_retention_limit"),
          ),
        )
        expect(older_topic.reload.tags).to be_empty
        expect(col_done.cards.reload).to contain_exactly(retained_card)
        expect(history.count).to eq(history_count)
        expect(messages).to be_empty
      end

      it "adds a newer topic, prunes the older card and refreshes the initiating browser" do
        newer_topic = Fabricate(:topic, category:, bumped_at: 1.day.ago)
        floater = Fabricate(:boards_card, board:, column: col_done)

        messages =
          MessageBus.track_publish("/boards/#{board.id}") do
            stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
              post "/boards/api/boards/#{board.id}/cards.json",
                   params: {
                     client_id: "test-client",
                     card: {
                       column_id: col_done.id,
                       topic_id: newer_topic.id,
                     },
                   }
            end
          end

        expect(response.status).to eq(201)
        expect(col_done.cards.reload).to contain_exactly(
          floater,
          have_attributes(id: response.parsed_body.dig("card", "id"), topic_id: newer_topic.id),
        )
        expect(messages).to include(
          have_attributes(data: { type: "board_updated", client_id: nil }),
        )
      end
    end

    it "publishes a metadata-free update for a restricted topic card" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic, category: private_category)

      sign_in(admin)
      messages =
        MessageBus.track_publish("/boards/#{board.id}") do
          post "/boards/api/boards/#{board.id}/cards.json",
               params: {
                 card: {
                   column_id: col_todo.id,
                   topic_id: private_topic.id,
                 },
               }
        end

      expect(response.status).to eq(201)
      expect(response.parsed_body.dig("card", "topic_id")).to eq(private_topic.id)
      expect(messages).to contain_exactly(
        have_attributes(
          data: {
            type: "board_updated",
            client_id: nil,
          },
          group_ids: contain_exactly(write_group.id, read_group.id),
        ),
      )

      sign_in(reader)
      get "/boards/api/boards/#{board.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("columns", 0, "cards")).to eq([])
      expect(response.body).not_to include(private_topic.title)
    end

    it "creates a topic card when the topic already has a card in another column" do
      existing_card = Fabricate(:boards_topic_card, board:, column: col_recent, topic:)
      sign_in(admin)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: topic.id,
             },
           }

      expect(response.status).to eq(201)
      card_id = response.parsed_body.dig("card", "id")
      expect(board.cards.where(topic:)).to contain_exactly(
        have_attributes(id: existing_card.id, column_id: col_recent.id),
        have_attributes(id: card_id, column_id: col_todo.id),
      )
    end

    it "returns 404 when topic does not exist" do
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: -1,
             },
           }

      expect(response.status).to eq(404)
    end

    it "returns 404 when user cannot see the topic" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic, category: private_category)

      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: private_topic.id,
             },
           }

      expect(response.status).to eq(404)
    end

    it "rejects requests from users without write access" do
      sign_in(reader)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Sneaky card",
             },
           }

      expect(response.status).to eq(403)
    end

    it "rejects anonymous requests" do
      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Anon card",
             },
           }

      expect(response.status).to eq(403)
    end

    it "includes all_assigned_users in the response when assignments exist" do
      skip("requires discourse-assign") unless defined?(Assignment)

      assignee_1 = Fabricate(:user)
      assignee_2 = Fabricate(:user)
      post_in_topic = Fabricate(:post, topic: topic)
      Assignment.create!(
        target: topic,
        topic_id: topic.id,
        assigned_to: assignee_1,
        assigned_by_user: admin,
        active: true,
      )
      Assignment.create!(
        target: post_in_topic,
        topic_id: topic.id,
        assigned_to: assignee_2,
        assigned_by_user: admin,
        active: true,
      )

      sign_in(admin)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: topic.id,
             },
           }

      expect(response.status).to eq(201)
      all_assigned = response.parsed_body.dig("card", "topic", "all_assigned_users")
      expect(all_assigned).to be_present
      usernames = all_assigned.map { |u| u["username"] }
      expect(usernames).to include(assignee_1.username, assignee_2.username)
    end

    it "creates a floater card assigned to a user" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      assignee = Fabricate(:user)
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Assigned task",
               assigned_to_name: assignee.username,
             },
           }

      expect(response.status).to eq(201)
      card = response.parsed_body["card"]
      expect(card["assigned_to"]["type"]).to eq("User")
      expect(card["assigned_to"]["username"]).to eq(assignee.username)
    end

    it "creates a floater card assigned to a group" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      group = Fabricate(:group)
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Group task",
               assigned_to_name: group.name,
             },
           }

      expect(response.status).to eq(201)
      card = response.parsed_body["card"]
      expect(card["assigned_to"]["type"]).to eq("Group")
      expect(card["assigned_to"]["name"]).to eq(group.name)
    end

    it "rejects an unknown assignee name" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Bad assignee",
               assigned_to_name: "nonexistent_user_or_group",
             },
           }

      expect(response.status).to eq(400)
    end

    it "rejects assigning a group the user cannot see" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      hidden_group = Fabricate(:group, visibility_level: Group.visibility_levels[:staff])
      sign_in(writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Hidden group",
               assigned_to_name: hidden_group.name,
             },
           }

      expect(response.status).to eq(400)
    end

    it "applies constraint_fix when creating a topic card" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      ford_tag = Fabricate(:tag, name: "create-ford")
      car_cat = Fabricate(:category, name: "CreateCars")
      board.update!(category_ids: [car_cat.id], tag_ids: [ford_tag.id])
      col_ford = board.columns.create!(title: "CreateFord", position: 2, tag_id: ford_tag.id)

      other_cat = Fabricate(:category, name: "CreateOther")
      mismatched_topic = Fabricate(:topic, category: other_cat, user: admin)
      Fabricate(:post, topic: mismatched_topic, user: admin)

      sign_in(admin)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_ford.id,
               topic_id: mismatched_topic.id,
             },
             constraint_fix: {
               category_id: car_cat.id,
               tag_names: %w[create-ford],
             },
           }

      expect(response.status).to eq(201)
      expect(mismatched_topic.reload.category_id).to eq(car_cat.id)
      expect(mismatched_topic.tags.map(&:name)).to include("create-ford")
    end

    it "combines an explicit category and tag repair with the destination column tag" do
      SiteSetting.tagging_enabled = true
      SiteSetting.disable_category_edit_notifications = false
      SiteSetting.create_post_for_category_and_tag_changes = true
      SiteSetting.whispers_allowed_groups = write_group.id.to_s
      Group.refresh_automatic_groups_for_user!(writer)

      repair_tag = Fabricate(:tag)
      column_tag = Fabricate(:tag)
      required_group = Fabricate(:tag_group, tags: [repair_tag, column_tag])
      destination_category =
        Fabricate(
          :category,
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: required_group, min_count: 2),
          ],
        )
      board.update!(category_ids: [destination_category.id], tag_ids: [repair_tag.id])
      destination = Fabricate(:boards_column, board:, tag: column_tag)
      moved_topic = Fabricate(:topic, category:, user: writer)
      Fabricate(:post, topic: moved_topic, user: writer)
      sign_in(writer)

      expect_enqueued_with(
        job: :notify_category_change,
        args: {
          post_id: moved_topic.first_post.id,
        },
      ) do
        expect_not_enqueued_with(
          job: :notify_tag_change,
          args: {
            post_id: moved_topic.first_post.id,
          },
        ) do
          post "/boards/api/boards/#{board.id}/cards.json",
               params: {
                 card: {
                   column_id: destination.id,
                   topic_id: moved_topic.id,
                 },
                 constraint_fix: {
                   category_id: destination_category.id,
                   tag_names: [repair_tag.name],
                 },
               }
          expect(response.status).to eq(201), response.body
        end
      end

      expect(moved_topic.reload.category).to eq(destination_category)
      expect(moved_topic.tags).to contain_exactly(repair_tag, column_tag)
      expect(
        moved_topic.posts.where(action_code: %w[category_changed tags_changed]).pluck(:action_code),
      ).to eq(["category_changed"])
    end

    it "rejects constraint_fix when creating a card without topic edit access" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      ford_tag = Fabricate(:tag, name: "create-protected-ford")
      car_cat = Fabricate(:category, name: "CreateProtectedCars")
      other_cat = Fabricate(:category, name: "CreateProtectedOther")
      board.update!(category_ids: [car_cat.id], tag_ids: [ford_tag.id])
      col_ford =
        board.columns.create!(title: "CreateProtectedFord", position: 2, tag_id: ford_tag.id)

      protected_topic = Fabricate(:topic, category: other_cat, user: admin)
      Fabricate(:post, topic: protected_topic, user: admin)

      sign_in(writer)

      expect {
        post "/boards/api/boards/#{board.id}/cards.json",
             params: {
               card: {
                 column_id: col_ford.id,
                 topic_id: protected_topic.id,
               },
               constraint_fix: {
                 category_id: car_cat.id,
                 tag_names: [ford_tag.name],
               },
             }
      }.not_to change { Boards::Card.count }

      expect(response.status).to eq(403)
      expect(protected_topic.reload.category_id).to eq(other_cat.id)
      expect(protected_topic.tags).to be_empty
    end

    it "rolls back topic changes when constraint_fix is insufficient and card creation is rejected" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      car_cat = Fabricate(:category, name: "RollbackCars")
      other_cat = Fabricate(:category, name: "RollbackOther")
      rollback_tag = Fabricate(:tag, name: "rollback-tag")
      rb_tag = Fabricate(:tag, name: "rb-create-#{SecureRandom.hex(4)}")
      board.update!(category_ids: [car_cat.id], tag_ids: [rb_tag.id])

      mismatched_topic = Fabricate(:topic, category: other_cat, user: admin)
      Fabricate(:post, topic: mismatched_topic, user: admin)

      sign_in(admin)

      # Fix category but not tags — topic still won't match on an untagged column
      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               topic_id: mismatched_topic.id,
             },
             constraint_fix: {
               category_id: car_cat.id,
             },
           }

      expect(response.status).to eq(400)
      expect(mismatched_topic.reload.category_id).to eq(other_cat.id)
    end
  end

  describe "PUT /boards/api/boards/:board_id/cards/:id" do
    it "updates attachment references without removing another editor's additions" do
      card = Fabricate(:boards_card, board:, column: col_todo)
      removed = Fabricate(:upload)
      retained = Fabricate(:upload)
      added = Fabricate(:upload, user: writer)
      Fabricate(:upload_reference, target: card, upload: removed)
      Fabricate(:upload_reference, target: card, upload: retained)
      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              attachment_upload_ids: [added.id],
              removed_attachment_upload_ids: [removed.id],
            },
          }

      expect(response.status).to eq(200)
      expect(card.attachments).to contain_exactly(retained, added)
    end

    it "rejects other users' uploads and rolls back the card edit" do
      card = Fabricate(:boards_card, board:, column: col_todo)
      upload = Fabricate(:upload)
      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              title: "Edited",
              attachment_upload_ids: [upload.id],
            },
          }

      expect(response.status).to eq(400)
      expect(card.reload.title).not_to eq("Edited")
    end

    it "rejects attachments on topic cards" do
      card = Fabricate(:boards_topic_card, board:, column: col_todo, topic:)
      upload = Fabricate(:upload, user: writer)
      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              attachment_upload_ids: [upload.id],
            },
          }

      expect(response.status).to eq(400)
      expect(card.attachments).to be_empty
    end

    it "rejects attachment changes when promoting a floater to a topic card" do
      card = Fabricate(:boards_card, board:, column: col_todo)
      upload = Fabricate(:upload, user: writer)
      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              topic_id: topic.id,
              attachment_upload_ids: [upload.id],
            },
          }

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to eq(
        [I18n.t("boards.errors.attachments_require_floater")],
      )
      expect(card.reload).to be_floater
    end

    it "keeps a floater when the promoted topic falls outside a tagged column's retention limit" do
      SiteSetting.tagging_enabled = true
      board.update!(category_ids: [category.id])
      older_topic = Fabricate(:topic, category:, bumped_at: 2.days.ago)
      newer_topic = Fabricate(:topic, category:, bumped_at: 1.day.ago)
      newer_topic.tags = [done_tag]
      retained_card = Fabricate(:boards_topic_card, board:, column: col_done, topic: newer_topic)
      floater = Fabricate(:boards_card, board:, column: col_done)
      sign_in(admin)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
        put "/boards/api/boards/#{board.id}/cards/#{floater.id}.json",
            params: {
              card: {
                topic_id: older_topic.id,
              },
            }
      end

      expect(response.status).to eq(400)
      expect(older_topic.reload.tags).to be_empty
      expect(floater.reload).to have_attributes(card_type: "floater", topic_id: nil)
      expect(col_done.cards.reload).to contain_exactly(retained_card, floater)
    end

    it "preserves the floater when adopting an existing topic card falls outside retention" do
      SiteSetting.tagging_enabled = true
      board.update!(category_ids: [category.id])
      older_topic = Fabricate(:topic, category:, tags: [done_tag], bumped_at: 2.days.ago)
      newer_topic = Fabricate(:topic, category:, tags: [done_tag], bumped_at: 1.day.ago)
      existing_card = col_done.cards.find_by!(topic: older_topic)
      retained_card = col_done.cards.find_by!(topic: newer_topic)
      floater = Fabricate(:boards_card, board:, column: col_done)
      sign_in(admin)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 1) do
        put "/boards/api/boards/#{board.id}/cards/#{floater.id}.json",
            params: {
              card: {
                topic_id: older_topic.id,
              },
            }
      end

      expect(response.status).to eq(400)
      expect(floater.reload).to be_floater
      expect(col_done.cards.reload).to contain_exactly(existing_card, retained_card, floater)
    end

    it "moves a floater card between columns" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Move me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      card.update_column(:column_changed_at, 2.days.ago)

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_done.id,
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.column_id).to eq(col_done.id)
      expect(card.column_changed_at).to be > 1.day.ago
      expect(response.parsed_body.dig("card", "column_changed_at")).to be_present
    end

    it "publishes refreshed topic memberships after moving a topic card" do
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
              params: {
                client_id: "test-client",
                card: {
                  column_id: col_done.id,
                },
              }
        end

      expect(response.status).to eq(200)
      membership_message = messages.find { |message| message.data[:reload_topic] }
      expect(membership_message.data).to eq(reload_topic: true, client_id: "test-client")
      expect(membership_message.data).not_to have_key(:board_memberships)
    end

    it "updates a floater card title" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Old title",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              title: "New title",
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.title).to eq("New title")
      expect(response.parsed_body["card"]["title"]).to eq("New title")
    end

    it "enqueues notes processing when notes are updated" do
      card = Fabricate(:boards_card, board:, column: col_todo)
      sign_in(writer)

      expect_enqueued_with(
        job: Jobs::Boards::ProcessCardNotes,
        args: {
          card_id: card.id,
          user_id: writer.id,
        },
      ) do
        put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
            params: {
              card: {
                notes: "https://example.com",
              },
            }
      end

      expect(response.status).to eq(200)
      expect(card.reload.notes_author_id).to eq(writer.id)
    end

    it "enqueues notes processing when notes change along with the column" do
      card = Fabricate(:boards_card, board:, column: col_todo)
      sign_in(writer)

      expect_enqueued_with(job: Jobs::Boards::ProcessCardNotes, args: { card_id: card.id }) do
        put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
            params: {
              card: {
                column_id: col_done.id,
                notes: "https://example.com",
              },
            }
      end

      expect(response.status).to eq(200)
      expect(card.reload.column_id).to eq(col_done.id)
    end

    it "rejects notes over the length limit before cooking them" do
      card = Fabricate(:boards_card, board:, column: col_todo)
      sign_in(writer)
      PrettyText.expects(:cook).never

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              notes: "a" * (Boards::Card::MAX_NOTES_LENGTH + 1),
            },
          }

      expect(response.status).to eq(400)
      expect(card.reload.notes).to be_nil
    end

    it "still saves other changes to a card whose existing notes are over the length limit" do
      card = Fabricate(:boards_card, board:, column: col_todo)
      long_notes = "a" * (Boards::Card::MAX_NOTES_LENGTH + 1)
      card.update_columns(notes: long_notes)
      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              title: "Renamed",
              notes: long_notes,
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.title).to eq("Renamed")
    end

    it "does not enqueue notes processing when notes are unchanged" do
      card = Fabricate(:boards_card, board:, column: col_todo, notes: "https://example.com")
      sign_in(writer)

      expect_not_enqueued_with(job: Jobs::Boards::ProcessCardNotes) do
        put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
            params: {
              card: {
                title: "Renamed",
                notes: "https://example.com",
              },
            }
      end
    end

    it "clears stale data and enqueues post-processing for a URL-only title update" do
      url = "https://github.com/discourse/discourse/pull/42462"
      card =
        board.cards.create!(
          card_type: :floater,
          title: "https://example.com/old",
          inline_onebox_data: {
            "url" => "https://example.com/old",
            "title" => "Old title",
          },
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      sign_in(writer)

      expect_enqueued_with(
        job: Jobs::Boards::CardPostProcess,
        args: {
          card_id: card.id,
          title: url,
        },
      ) do
        put "/boards/api/boards/#{board.id}/cards/#{card.id}.json", params: { card: { title: url } }
      end

      expect(response.status).to eq(200)
      expect(card.reload.inline_onebox_data).to be_nil
      expect(response.parsed_body.dig("card", "inline_onebox_data")).to be_nil
    end

    it "updates floater card tag ids" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Tag me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              tag_ids: [urgent_tag.id],
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.tag_ids).to eq([urgent_tag.id])
      expect(response.parsed_body.dig("card", "tag_ids")).to eq([urgent_tag.id])
      expect(response.parsed_body.dig("card", "tags").pluck("name")).to eq([urgent_tag.name])
    end

    it "omits restricted tags from update broadcasts" do
      hidden_tag = Fabricate(:tag, name: "secret-boards")
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_category.update!(allowed_tags: [hidden_tag.name])
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Retitle me",
          column_id: col_todo.id,
          position: 0,
          tag_ids: [urgent_tag.id, hidden_tag.id],
          created_by_id: admin.id,
        )

      sign_in(admin)

      messages =
        MessageBus.track_publish("/boards/#{board.id}") do
          put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
              params: {
                card: {
                  title: "Retitled",
                },
              }
        end

      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("card", "tags").pluck("name")).to contain_exactly(
        urgent_tag.name,
        hidden_tag.name,
      )
      expect(messages.size).to eq(1)
      expect(messages.first.data[:type]).to eq("card_updated")
      expect(messages.first.data[:card][:tag_ids]).to contain_exactly(urgent_tag.id)
      expect(messages.first.data[:card][:tags].map { |tag| tag[:name] }).to contain_exactly(
        urgent_tag.name,
      )
    end

    it "rejects unknown floater card tag ids on update" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Bad update",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              tag_ids: [urgent_tag.id + 1000],
            },
          }

      expect(response.status).to eq(400)
    end

    it "rejects hidden floater card tag ids on update" do
      hidden_tag = Fabricate(:tag, name: "staff-update")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Bad update",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              tag_ids: [hidden_tag.id],
            },
          }

      expect(response.status).to eq(400)
      expect(card.reload.tag_ids).to be_empty
    end

    it "preserves notes when omitted from floater updates" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Keep details",
          notes: "Keep this note",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              title: "Updated title only",
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.notes).to eq("Keep this note")
    end

    it "returns 404 when updating a topic card whose topic is hidden from the user" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic, category: private_category)
      private_card =
        board.cards.create!(
          card_type: :topic,
          topic_id: private_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{private_card.id}.json",
          params: {
            card: {
              column_id: col_todo.id,
            },
          }

      expect(response.status).to eq(404)
      expect(response.body).not_to include(private_topic.title)
    end

    it "applies topic mutations when moving a topic card to a new column" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_done.id,
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.column_id).to eq(col_done.id)
      expect(topic.reload.tags.map(&:name)).to include("done")
    end

    it "reorders within the same column" do
      card1 =
        board.cards.create!(
          card_type: :floater,
          title: "First",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      card2 =
        board.cards.create!(
          card_type: :floater,
          title: "Second",
          column_id: col_todo.id,
          position: 1,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card1.id}.json",
          params: {
            card: {
              column_id: col_todo.id,
              after_card_id: card2.id,
            },
          }

      expect(response.status).to eq(200)
      expect(card2.reload.position).to be < card1.reload.position
    end

    it "moves cards into column sorted by recency at the top" do
      existing =
        board.cards.create!(
          card_type: :floater,
          title: "Existing",
          column_id: col_recent.id,
          position: 0,
          created_by_id: admin.id,
        )
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Move me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_recent.id,
              after_card_id: existing.id,
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.column_id).to eq(col_recent.id)
      expect(card.position).to be < existing.reload.position
      expect(response.parsed_body.dig("card", "recency_at")).to be_present
    end

    it "rejects same-column reordering in column sorted by recency" do
      card1 =
        board.cards.create!(
          card_type: :floater,
          title: "First",
          column_id: col_recent.id,
          position: 0,
          created_by_id: admin.id,
        )
      card2 =
        board.cards.create!(
          card_type: :floater,
          title: "Second",
          column_id: col_recent.id,
          position: 1,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card1.id}.json",
          params: {
            card: {
              column_id: col_recent.id,
              after_card_id: card2.id,
            },
          }

      expect(response.status).to eq(400)
      expect(card1.reload.position).to eq(0)
    end

    it "promotes a floater card and clears its attachment references without editing the topic" do
      first_post = Fabricate(:post, topic:, user: writer)
      original_raw = first_post.raw
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Promote me",
          notes: "Some notes",
          tag_ids: [urgent_tag.id],
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      Fabricate(:upload_reference, target: card)

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              topic_id: topic.id,
            },
          }

      expect(response.status).to eq(200)
      result = response.parsed_body["card"]
      expect(result["card_type"]).to eq("topic")
      expect(result["topic_id"]).to eq(topic.id)
      expect(result["title"]).to be_nil
      expect(result["notes"]).to be_nil
      expect(result["tags"]).to eq([])

      card.reload
      expect(card.topic_id).to eq(topic.id)
      expect(card).to be_topic
      expect(card.title).to be_nil
      expect(card.notes).to be_nil
      expect(card.tag_ids).to eq([])
      expect(card.attachment_references).to be_empty
      expect(first_post.reload.raw).to eq(original_raw)
      expect(first_post.uploads).to be_empty
    end

    it "preserves both cards when the destination already contains the topic" do
      moving_card = Fabricate(:boards_topic_card, board:, column: col_todo, topic:)
      destination_card = Fabricate(:boards_topic_card, board:, column: col_recent, topic:)
      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{moving_card.id}.json",
          params: {
            card: {
              column_id: col_recent.id,
            },
          }

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("invalid_params", message: I18n.t("boards.errors.topic_already_in_column")),
      )
      expect(board.cards.where(topic:)).to contain_exactly(
        have_attributes(id: moving_card.id, column_id: col_todo.id),
        have_attributes(id: destination_card.id, column_id: col_recent.id),
      )
    end

    it "promotes a floater adopting an existing topic card in the same column" do
      existing_topic_card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      floater =
        board.cards.create!(
          card_type: :floater,
          title: "Promote me",
          column_id: col_todo.id,
          position: 1,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{floater.id}.json",
          params: {
            card: {
              topic_id: topic.id,
            },
          }

      expect(response.status).to eq(200)
      result = response.parsed_body["card"]
      expect(result["card_type"]).to eq("topic")
      expect(result["topic_id"]).to eq(topic.id)
      expect(result["column_id"]).to eq(col_todo.id)

      existing_topic_card.reload
      expect(existing_topic_card.column_id).to eq(col_todo.id)

      expect(Boards::Card.find_by(id: floater.id)).to be_nil
    end

    it "includes adopted_floater_id in response when adopting an existing topic card" do
      existing_topic_card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      floater =
        board.cards.create!(
          card_type: :floater,
          title: "Promote me",
          column_id: col_todo.id,
          position: 1,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{floater.id}.json",
          params: {
            card: {
              topic_id: topic.id,
            },
          }

      expect(response.status).to eq(200)
      body = response.parsed_body
      expect(body["adopted_floater_id"]).to eq(floater.id)
      expect(body["card"]["topic_id"]).to eq(topic.id)
    end

    it "publishes card_deleted + board_updated events for adoption" do
      existing_topic_card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      floater =
        board.cards.create!(
          card_type: :floater,
          title: "Promote me",
          column_id: col_todo.id,
          position: 1,
          created_by_id: admin.id,
        )

      sign_in(admin)

      messages =
        MessageBus.track_publish("/boards/#{board.id}") do
          put "/boards/api/boards/#{board.id}/cards/#{floater.id}.json",
              params: {
                card: {
                  topic_id: topic.id,
                },
              }
        end

      expect(response.status).to eq(200)
      types = messages.map { |m| m.data[:type] }
      expect(types).to contain_exactly("card_deleted", "board_updated")
    end

    it "rejects promoting a floater to a topic the user cannot see" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic, category: private_category)

      card =
        board.cards.create!(
          card_type: :floater,
          title: "Promote me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              topic_id: private_topic.id,
            },
          }

      expect(response.status).to eq(403)
      expect(card.reload).to be_floater
    end

    it "includes all_assigned_users in the response after a topic card move" do
      skip("requires discourse-assign") unless defined?(Assignment)

      assignee = Fabricate(:user)
      Assignment.create!(
        target: topic,
        topic_id: topic.id,
        assigned_to: assignee,
        assigned_by_user: admin,
        active: true,
      )

      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_done.id,
            },
          }

      expect(response.status).to eq(200)
      all_assigned = response.parsed_body.dig("card", "topic", "all_assigned_users")
      expect(all_assigned).to be_present
      expect(all_assigned.first["username"]).to eq(assignee.username)
    end

    it "assigns a user to a floater card" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      card =
        board.cards.create!(
          card_type: :floater,
          title: "Assign me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      assignee = Fabricate(:user)

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              assigned_to_name: assignee.username,
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.assigned_to).to eq(assignee)
      result = response.parsed_body["card"]
      expect(result["assigned_to"]["type"]).to eq("User")
      expect(result["assigned_to"]["username"]).to eq(assignee.username)
    end

    it "assigns a group to a floater card" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      card =
        board.cards.create!(
          card_type: :floater,
          title: "Assign group",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      group = Fabricate(:group)

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              assigned_to_name: group.name,
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.assigned_to).to eq(group)
      result = response.parsed_body["card"]
      expect(result["assigned_to"]["type"]).to eq("Group")
      expect(result["assigned_to"]["name"]).to eq(group.name)
    end

    it "unassigns a floater card" do
      assignee = Fabricate(:user)
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Unassign me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
          assigned_to: assignee,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              assigned_to_name: "",
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.assigned_to).to be_nil
      expect(response.parsed_body["card"]["assigned_to"]).to be_nil
    end

    it "does not silently clear assignment for unknown assignee name" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      assignee = Fabricate(:user)
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Keep assignee",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
          assigned_to: assignee,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              assigned_to_name: "nonexistent_user_or_group",
            },
          }

      expect(response.status).to eq(400)
      expect(card.reload.assigned_to).to eq(assignee)
    end

    it "rejects updating assignment to a group the user cannot see" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      assign_group.add(writer)

      card =
        board.cards.create!(
          card_type: :floater,
          title: "Hidden group",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      hidden_group = Fabricate(:group, visibility_level: Group.visibility_levels[:staff])

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              assigned_to_name: hidden_group.name,
            },
          }

      expect(response.status).to eq(400)
      expect(card.reload.assigned_to).to be_nil
    end

    it "clears card-level assignment when promoting a floater to a topic card" do
      skip("requires discourse-assign") unless defined?(::Assigner)
      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s

      assignee = Fabricate(:user)
      assign_group.add(assignee)
      Fabricate(:post, topic: topic)

      card =
        board.cards.create!(
          card_type: :floater,
          title: "Promote me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
          assigned_to: assignee,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              topic_id: topic.id,
            },
          }

      expect(response.status).to eq(200)
      card.reload
      expect(card.assigned_to_id).to be_nil
      expect(card.assigned_to_type).to be_nil
    end

    it "carries over card assignment to the topic on promotion" do
      skip("requires discourse-assign") unless defined?(Assignment)

      SiteSetting.assign_enabled = true
      assign_group = Fabricate(:group)
      assignee = Fabricate(:user)
      assign_group.add(assignee)
      SiteSetting.assign_allowed_on_groups = assign_group.id.to_s
      Fabricate(:post, topic: topic)

      card =
        board.cards.create!(
          card_type: :floater,
          title: "Promote me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
          assigned_to: assignee,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              topic_id: topic.id,
            },
          }

      expect(response.status).to eq(200)
      assignment = Assignment.find_by(target: topic, active: true)
      expect(assignment).to be_present
      expect(assignment.assigned_to).to eq(assignee)
    end

    it "rejects requests from users without write access" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Protected",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(reader)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              title: "Hacked",
            },
          }

      expect(response.status).to eq(403)
    end
  end

  describe "PUT /boards/api/boards/:board_id/cards/:id with constraint_fix" do
    fab!(:ford_tag) { Fabricate(:tag, name: "ford") }
    fab!(:chevy_tag) { Fabricate(:tag, name: "chevy") }
    fab!(:car_category) { Fabricate(:category, name: "Cars") }
    fab!(:boat_category) { Fabricate(:category, name: "Boats") }

    it "applies category fix and moves the card" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [car_category.id], tag_ids: [ford_tag.id, chevy_tag.id])
      col_ford = board.columns.create!(title: "Ford", position: 2, tag_id: ford_tag.id)

      boat_topic = Fabricate(:topic, category: boat_category, tags: [ford_tag], user: admin)
      Fabricate(:post, topic: boat_topic, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: boat_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_ford.id,
            },
            constraint_fix: {
              category_id: car_category.id,
            },
          }
      expect(response.status).to eq(200)
      expect(card.reload.column_id).to eq(col_ford.id)
      expect(boat_topic.reload.category_id).to eq(car_category.id)
    end

    it "applies tag fix and moves the card" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [category.id], tag_ids: [ford_tag.id, chevy_tag.id])
      col_ford = board.columns.create!(title: "Ford", position: 2, tag_id: ford_tag.id)

      car_topic = Fabricate(:topic, category: category, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: car_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_ford.id,
            },
            constraint_fix: {
              tag_names: %w[ford],
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.column_id).to eq(col_ford.id)
      expect(car_topic.reload.tags.map(&:name)).to include("ford")
    end

    it "rejects tag fix without topic edit access" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [category.id], tag_ids: [ford_tag.id, chevy_tag.id])
      col_ford = board.columns.create!(title: "ProtectedFord", position: 2, tag_id: ford_tag.id)

      protected_topic = Fabricate(:topic, category: category, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: protected_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_ford.id,
            },
            constraint_fix: {
              tag_names: [ford_tag.name],
            },
          }

      expect(response.status).to eq(403)
      expect(card.reload.column_id).to eq(col_todo.id)
      expect(protected_topic.reload.tags).to be_empty
    end

    it "applies both category and tag fix" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [car_category.id], tag_ids: [ford_tag.id, chevy_tag.id])
      col_chevy = board.columns.create!(title: "Chevy", position: 2, tag_id: chevy_tag.id)

      mismatched_topic = Fabricate(:topic, category: boat_category, user: admin)
      Fabricate(:post, topic: mismatched_topic, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: mismatched_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_chevy.id,
            },
            constraint_fix: {
              category_id: car_category.id,
              tag_names: %w[chevy],
            },
          }

      expect(response.status).to eq(200)
      expect(card.reload.column_id).to eq(col_chevy.id)
      expect(mismatched_topic.reload.category_id).to eq(car_category.id)
      expect(mismatched_topic.tags.map(&:name)).to include("chevy")
    end

    it "rejects constraint_fix with a category not in board constraints" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [car_category.id], tag_ids: [ford_tag.id, chevy_tag.id])
      col_ford = board.columns.create!(title: "Ford", position: 2, tag_id: ford_tag.id)

      other_category = Fabricate(:category, name: "Planes")
      boat_topic = Fabricate(:topic, category: boat_category, tags: [ford_tag], user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: boat_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_ford.id,
            },
            constraint_fix: {
              category_id: other_category.id,
            },
          }

      expect(response.status).to eq(400)
    end

    it "rejects constraint_fix with tags not in board constraints" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [category.id], tag_ids: [ford_tag.id, chevy_tag.id])
      col_ford = board.columns.create!(title: "Ford", position: 2, tag_id: ford_tag.id)

      rogue_tag = Fabricate(:tag, name: "rogue")
      car_topic = Fabricate(:topic, category: category, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: car_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_ford.id,
            },
            constraint_fix: {
              tag_names: [rogue_tag.name],
            },
          }

      expect(response.status).to eq(400)
    end

    it "rejects category fix on a tag-only board" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [], tag_ids: [ford_tag.id, chevy_tag.id])
      col_ford = board.columns.create!(title: "Ford", position: 2, tag_id: ford_tag.id)

      car_topic = Fabricate(:topic, category: category, user: admin)
      Fabricate(:post, topic: car_topic, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: car_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_ford.id,
            },
            constraint_fix: {
              category_id: car_category.id,
            },
          }

      expect(response.status).to eq(400)
    end

    it "rejects tag fix on a category-only board" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      board.update!(category_ids: [car_category.id], tag_ids: [])

      car_topic = Fabricate(:topic, category: boat_category, user: admin)
      Fabricate(:post, topic: car_topic, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: car_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_done.id,
            },
            constraint_fix: {
              tag_names: %w[ford],
            },
          }

      expect(response.status).to eq(400)
    end

    it "rolls back topic changes when move fails after constraint_fix" do
      SiteSetting.tagging_enabled = true
      allow(Boards::TopicSync).to receive(:sync_topic)

      rb_tag = Fabricate(:tag, name: "rb-update-#{SecureRandom.hex(4)}")
      board.update!(category_ids: [car_category.id], tag_ids: [rb_tag.id])

      # Topic has wrong category and no board tags
      boat_topic = Fabricate(:topic, category: boat_category, user: admin)
      Fabricate(:post, topic: boat_topic, user: admin)
      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: boat_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(admin)

      # Fix category only — col_done adds done_tag (not in board.tag_ids),
      # and topic has no board tags, so the projected tags do not satisfy the board filter
      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              column_id: col_done.id,
            },
            constraint_fix: {
              category_id: car_category.id,
            },
          }

      expect(response.status).to eq(400)
      expect(boat_topic.reload.category_id).to eq(boat_category.id)
      expect(card.reload.column_id).to eq(col_todo.id)
    end
  end

  describe "DELETE /boards/api/boards/:board_id/cards/:id" do
    it "destroys a floater card" do
      card =
        board.cards.create!(
          card_type: :floater,
          title: "Delete me",
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )
      attachment = Fabricate(:upload_reference, target: card)

      sign_in(writer)

      expect { delete "/boards/api/boards/#{board.id}/cards/#{card.id}.json" }.to change {
        Boards::Card.count
      }.by(-1)

      expect(response.status).to eq(204)
      expect(UploadReference.exists?(attachment.id)).to eq(false)
    end

    it "destroys a topic card" do
      board.update!(category_ids: [category.id])

      card =
        board.cards.create!(
          card_type: :topic,
          topic_id: topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      messages =
        MessageBus.track_publish do
          expect do
            delete "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
                   params: {
                     client_id: "test-client",
                   }
          end.to change { Boards::Card.count }.by(-1)
        end

      expect(response.status).to eq(204)
      expect(messages).to contain_exactly(
        have_attributes(
          channel: "/boards/#{board.id}",
          data: {
            type: "board_updated",
            client_id: "test-client",
          },
          group_ids: contain_exactly(write_group.id, read_group.id),
        ),
        have_attributes(
          channel: "/topic/#{topic.id}",
          data: {
            reload_topic: true,
            client_id: "test-client",
          },
        ),
      )
    end

    it "returns 404 when deleting a topic card whose topic is hidden" do
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      private_topic = Fabricate(:topic, category: private_category)
      private_card =
        board.cards.create!(
          card_type: :topic,
          topic_id: private_topic.id,
          column_id: col_todo.id,
          position: 0,
          created_by_id: admin.id,
        )

      sign_in(writer)

      expect {
        delete "/boards/api/boards/#{board.id}/cards/#{private_card.id}.json"
      }.not_to change { Boards::Card.count }

      expect(response.status).to eq(404)
      expect(response.body).not_to include(private_topic.title)
    end
  end

  describe "archived card mutation protection" do
    fab!(:card) { Fabricate(:boards_card, board:, column: col_todo) }

    before do
      board.update!(archived: true)
      sign_in(admin)
    end

    it "rejects creating, moving, editing, deleting, and clearing cards" do
      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "New",
             },
           }
      expect(response.status).to eq(403)

      put "/boards/api/boards/#{board.id}/cards/#{card.id}.json",
          params: {
            card: {
              title: "Edited",
              column_id: col_done.id,
            },
          }
      expect(response.status).to eq(403)

      delete "/boards/api/boards/#{board.id}/cards/#{card.id}.json"
      expect(response.status).to eq(403)

      delete "/boards/api/boards/#{board.id}/columns/#{col_todo.id}/cards.json"
      expect(response.status).to eq(403)
      expect(board.cards.pluck(:id)).to eq([card.id])
    end
  end

  describe "silenced writer protection" do
    fab!(:silenced_writer, :user)
    fab!(:card_author, :user)
    fab!(:victim_card) do
      board.cards.create!(
        card_type: :floater,
        title: "Original title",
        notes: "original notes",
        column_id: col_todo.id,
        position: 0,
        created_by_id: card_author.id,
      )
    end

    before do
      write_group.add(silenced_writer)
      silenced_writer.update!(silenced_till: 1.day.from_now)
      silenced_writer.reload
    end

    it "blocks a silenced board writer from creating and rewriting cards" do
      sign_in(silenced_writer)

      post "/boards/api/boards/#{board.id}/cards.json",
           params: {
             card: {
               column_id: col_todo.id,
               title: "Spam by silenced writer",
               notes: "buy at spam.example.com",
             },
           }
      expect(response.status).to eq(403)

      put "/boards/api/boards/#{board.id}/cards/#{victim_card.id}.json",
          params: {
            card: {
              title: "Rewritten by silenced writer",
            },
          }
      expect(response.status).to eq(403)

      expect(victim_card.reload.title).to eq("Original title")
      expect(victim_card.notes).to eq("original notes")
      expect(board.cards.where("title LIKE 'Spam%'")).to be_empty
    end
  end
end
