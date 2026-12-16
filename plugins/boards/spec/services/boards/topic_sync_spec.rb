# frozen_string_literal: true

RSpec.describe Boards::TopicSync do
  fab!(:admin)
  fab!(:category) { Fabricate(:category, name: "Todo") }
  fab!(:tag_a) { Fabricate(:tag, name: "sync-alpha") }
  fab!(:tag_b) { Fabricate(:tag, name: "sync-beta") }
  fab!(:topic) { Fabricate(:topic, category: category) }
  fab!(:read_group, :group)
  fab!(:write_group, :group)
  fab!(:co_owner, :user)

  before { enable_current_plugin }

  it "ignores topics before they are persisted" do
    board =
      Boards::Board.create!(
        name: "Unsaved Topic Board",
        slug: "unsaved-topic-board",
        category_ids: [category.id],
        created_by_id: admin.id,
      )
    board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
    unsaved_topic = Topic.new(category: category, tags: [tag_a])

    expect { described_class.sync_topic(unsaved_topic) }.not_to change { Boards::Card.count }
  end

  it "does not auto-create cards in unconstrained columns" do
    board =
      Boards::Board.create!(
        name: "Todo Board",
        slug: "todo-board",
        category_ids: [category.id],
        created_by_id: admin.id,
      )
    board.columns.create!(title: "Backlog", position: 0)

    expect { described_class.sync_topic(topic) }.not_to change { Boards::Card.count }
  end

  it "creates an auto card when board tag matches and column tag matches" do
    tagged_topic = Fabricate(:topic, tags: [tag_a])
    board =
      Boards::Board.create!(
        name: "Tag Board",
        slug: "tag-board",
        tag_ids: [tag_a.id],
        created_by_id: admin.id,
      )
    column = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

    expect { described_class.sync_topic(tagged_topic) }.to change { Boards::Card.count }.by(1)

    card = Boards::Card.last
    expect(card.column_id).to eq(column.id)
    expect(card.column_changed_at).to be_present
  end

  it "publishes board updates for created topic cards to board ACL groups and owners" do
    tagged_topic = Fabricate(:topic, tags: [tag_a])
    board =
      Boards::Board.create!(
        name: "ACL Tag Board",
        slug: "acl-tag-board",
        tag_ids: [tag_a.id],
        created_by_id: admin.id,
      )
    board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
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
    Fabricate(
      :access_control_list_with_users,
      target: board,
      permission: Acl::Permissions::OWNER,
      users: [co_owner],
    )

    messages =
      MessageBus.track_publish("/boards/#{board.id}") { described_class.sync_topic(tagged_topic) }

    expect(messages.size).to eq(1)
    expect(messages.first.data).to eq(type: "board_updated", client_id: nil)
    expect(messages.first.group_ids).to contain_exactly(read_group.id, write_group.id)
    expect(messages.first.user_ids).to contain_exactly(co_owner.id)
  end

  it "publishes board updates for created topic cards without group restrictions for anonymous board ACLs" do
    tagged_topic = Fabricate(:topic, tags: [tag_a])
    board =
      Boards::Board.create!(
        name: "Anonymous ACL Tag Board",
        slug: "anonymous-acl-tag-board",
        tag_ids: [tag_a.id],
        created_by_id: admin.id,
      )
    board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
    Fabricate(
      :access_control_list,
      target: board,
      permission: "view",
      allowed_group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
    )
    Fabricate(
      :access_control_list_with_users,
      target: board,
      permission: Acl::Permissions::OWNER,
      users: [co_owner],
    )

    messages =
      MessageBus.track_publish("/boards/#{board.id}") { described_class.sync_topic(tagged_topic) }

    expect(messages.size).to eq(1)
    expect(messages.first.data).to eq(type: "board_updated", client_id: nil)
    expect(messages.first.group_ids).to be_nil
    expect(messages.first.user_ids).to be_nil
  end

  it "does not match topics when board has no constraints" do
    board =
      Boards::Board.create!(
        name: "No Filter Board",
        slug: "no-filter-board",
        created_by_id: admin.id,
      )
    board.columns.create!(title: "Backlog", position: 0)

    expect { described_class.sync_topic(topic) }.not_to change { Boards::Card.count }
  end

  it "does not delete existing cards on unconstrained boards" do
    board =
      Boards::Board.create!(name: "Manual Board", slug: "manual-board", created_by_id: admin.id)
    column = board.columns.create!(title: "Backlog", position: 0)

    board.cards.create!(
      topic_id: topic.id,
      card_type: :topic,
      column_id: column.id,
      position: 0,
      created_by_id: admin.id,
    )

    expect { described_class.sync_topic(topic) }.not_to change { Boards::Card.count }
  end

  it "does not match topics in wrong category" do
    other_category = Fabricate(:category)
    board =
      Boards::Board.create!(
        name: "Wrong Cat Board",
        slug: "wrong-cat-board",
        category_ids: [other_category.id],
        created_by_id: admin.id,
      )
    board.columns.create!(title: "Backlog", position: 0)

    expect { described_class.sync_topic(topic) }.not_to change { Boards::Card.count }
  end

  it "places a topic in multiple columns when it matches multiple column tags" do
    multi_topic = Fabricate(:topic, category: category, tags: [tag_a, tag_b])

    board =
      Boards::Board.create!(
        name: "Multi Column Board",
        slug: "multi-column-board",
        category_ids: [category.id],
        created_by_id: admin.id,
      )
    col_a = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
    col_b = board.columns.create!(title: "Beta", position: 1, tag_id: tag_b.id)

    expect { described_class.sync_topic(multi_topic) }.to change { Boards::Card.count }.by(2)

    expect(board.cards.where(topic_id: multi_topic.id).pluck(:column_id)).to contain_exactly(
      col_a.id,
      col_b.id,
    )
  end

  it "removes a manually-placed card when the board category no longer matches" do
    board =
      Boards::Board.create!(
        name: "Remove Auto Board",
        slug: "remove-auto-board",
        category_ids: [category.id],
        created_by_id: admin.id,
      )
    column = board.columns.create!(title: "Backlog", position: 0)
    board.cards.create!(
      topic_id: topic.id,
      card_type: :topic,
      column_id: column.id,
      position: 0,
      created_by_id: admin.id,
    )

    other_category = Fabricate(:category)
    board.update!(category_ids: [other_category.id])

    expect { described_class.sync_topic(topic) }.to change {
      board.cards.where(topic_id: topic.id).count
    }.from(1).to(0)
  end

  it "removes cards when board constraints no longer match" do
    board =
      Boards::Board.create!(
        name: "Constraint Board",
        slug: "constraint-board",
        category_ids: [category.id],
        created_by_id: admin.id,
      )
    column = board.columns.create!(title: "Backlog", position: 0)

    board.cards.create!(
      topic_id: topic.id,
      card_type: :topic,
      column_id: column.id,
      position: 0,
      created_by_id: admin.id,
    )

    other_category = Fabricate(:category)
    board.update!(category_ids: [other_category.id])
    described_class.sync_topic(topic)

    expect(board.cards.where(topic_id: topic.id).count).to eq(0)
  end

  it "removes an auto card when column tag no longer matches topic" do
    tagged_topic = Fabricate(:topic, category: category, tags: [tag_a])

    board =
      Boards::Board.create!(
        name: "Tag Miss Board",
        slug: "tag-miss-board",
        category_ids: [category.id],
        created_by_id: admin.id,
      )
    col = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

    described_class.sync_topic(tagged_topic)
    expect(board.cards.where(topic_id: tagged_topic.id, column_id: col.id).count).to eq(1)

    col.update!(tag_id: tag_b.id)

    expect { described_class.sync_topic(tagged_topic) }.to change {
      board.cards.where(topic_id: tagged_topic.id).count
    }.from(1).to(0)
  end

  it "rolls back sync changes when apply fails part way through" do
    tagged_topic = Fabricate(:topic, category: category, tags: [tag_a])

    board =
      Boards::Board.create!(
        name: "Atomic Board",
        slug: "atomic-board",
        category_ids: [category.id],
        created_by_id: admin.id,
      )
    board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

    described_class.sync_topic(tagged_topic)
    expect(board.cards.where(topic_id: tagged_topic.id).count).to eq(1)

    other_category = Fabricate(:category)
    board.update!(category_ids: [other_category.id])

    described_class.stubs(:execute_sync_changes).raises(StandardError.new("create boom"))

    expect { described_class.sync_topic(tagged_topic) }.to raise_error(StandardError, "create boom")
    expect(board.cards.where(topic_id: tagged_topic.id).count).to eq(1)
  end

  it "retries once when a unique topic-card violation happens" do
    attempts = 0

    described_class.send(:with_topic_sync_retry) do
      attempts += 1
      if attempts == 1
        raise ActiveRecord::RecordNotUnique.new("idx_kanban_cards_unique_topic_per_column")
      end
    end

    expect(attempts).to eq(2)
  end

  it "removes cards when topic is removed" do
    board = Boards::Board.create!(name: "Todo Board", slug: "todo-board-3", created_by_id: admin.id)
    column = board.columns.create!(title: "Backlog", position: 0)

    board.cards.create!(
      topic_id: topic.id,
      card_type: :topic,
      column_id: column.id,
      position: 0,
      created_by_id: admin.id,
    )

    expect { described_class.remove_topic(topic.id) }.to change { Boards::Card.count }.by(-1)
  end

  it "publishes topic card removals to board ACL groups and owners" do
    board =
      Boards::Board.create!(
        name: "ACL Remove Board",
        slug: "acl-remove-board",
        created_by_id: admin.id,
      )
    column = board.columns.create!(title: "Backlog", position: 0)
    board.cards.create!(
      topic_id: topic.id,
      card_type: :topic,
      column_id: column.id,
      position: 0,
      created_by_id: admin.id,
    )
    Fabricate(
      :access_control_list_with_groups,
      target: board,
      permission: "view",
      groups: [read_group],
    )
    Fabricate(
      :access_control_list_with_users,
      target: board,
      permission: Acl::Permissions::OWNER,
      users: [co_owner],
    )

    messages =
      MessageBus.track_publish("/boards/#{board.id}") { described_class.remove_topic(topic.id) }

    expect(messages.size).to eq(1)
    expect(messages.first.data).to eq(type: "board_updated", client_id: nil)
    expect(messages.first.group_ids).to contain_exactly(read_group.id)
    expect(messages.first.user_ids).to contain_exactly(co_owner.id)
  end

  describe "multi-column card semantics" do
    it "creates auto cards in other columns when a card exists in one column" do
      multi_topic = Fabricate(:topic, category: category, tags: [tag_a, tag_b])

      board =
        Boards::Board.create!(
          name: "Manual In Multi Board",
          slug: "manual-in-multi-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      col_a = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
      col_b = board.columns.create!(title: "Beta", position: 1, tag_id: tag_b.id)

      board.cards.create!(
        topic_id: multi_topic.id,
        card_type: :topic,
        column_id: col_a.id,
        position: 0,
        created_by_id: admin.id,
      )

      expect { described_class.sync_topic(multi_topic) }.to change { Boards::Card.count }.by(1)

      expect(board.cards.where(topic_id: multi_topic.id).pluck(:column_id)).to contain_exactly(
        col_a.id,
        col_b.id,
      )
    end

    it "cleans up auto cards while preserving manually created cards after tag change" do
      tagged_topic = Fabricate(:topic, category: category, tags: [tag_a, tag_b])

      board =
        Boards::Board.create!(
          name: "Preserve Manual Board",
          slug: "preserve-manual-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      col_a = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
      col_b = board.columns.create!(title: "Beta", position: 1, tag_id: tag_b.id)

      board.cards.create!(
        topic_id: tagged_topic.id,
        card_type: :topic,
        column_id: col_a.id,
        position: 0,
        created_by_id: admin.id,
      )

      described_class.sync_topic(tagged_topic)
      expect(board.cards.where(topic_id: tagged_topic.id).count).to eq(2)

      other_tag = Fabricate(:tag, name: "sync-other")
      col_b.update!(tag_id: other_tag.id)
      described_class.sync_topic(tagged_topic)

      expect(board.cards.where(topic_id: tagged_topic.id).count).to eq(1)
      remaining = board.cards.find_by(topic_id: tagged_topic.id)
      expect(remaining.column_id).to eq(col_a.id)
    end
  end

  describe "sticky catch-all columns" do
    it "does not relocate a card between catch-all columns on re-sync" do
      board =
        Boards::Board.create!(
          name: "Sticky Board",
          slug: "sticky-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )

      col_a = board.columns.create!(title: "Column A", position: 0)
      col_b = board.columns.create!(title: "Column B", position: 1)

      # Manually place in column B (not the lowest-ID catch-all)
      board.cards.create!(
        topic_id: topic.id,
        card_type: :topic,
        column_id: col_b.id,
        position: 0,
        created_by_id: admin.id,
      )

      described_class.sync_topic(topic)

      card = board.cards.find_by(topic_id: topic.id)
      expect(card.column_id).to eq(col_b.id)
    end

    it "does not auto-place a topic in unconstrained columns" do
      board =
        Boards::Board.create!(
          name: "First Catchall Board",
          slug: "first-catchall-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )

      board.columns.create!(title: "Column A", position: 0)
      board.columns.create!(title: "Column B", position: 1)

      expect { described_class.sync_topic(topic) }.not_to change { Boards::Card.count }
    end

    it "does not place a tagged topic in a catch-all column" do
      tagged_topic = Fabricate(:topic, category: category, tags: [tag_a])

      board =
        Boards::Board.create!(
          name: "No Catchall Board",
          slug: "no-catchall-for-tagged",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      col_tagged = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
      board.columns.create!(title: "Backlog", position: 1)

      described_class.sync_topic(tagged_topic)

      cards = board.cards.where(topic_id: tagged_topic.id)
      expect(cards.count).to eq(1)
      expect(cards.first.column_id).to eq(col_tagged.id)
    end

    it "removes a card when a topic loses its column tag instead of falling to unconstrained" do
      tagged_topic = Fabricate(:topic, category: category, tags: [tag_a])

      board =
        Boards::Board.create!(
          name: "Fallback Board",
          slug: "fallback-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      col_tagged = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
      board.columns.create!(title: "Backlog", position: 1)

      described_class.sync_topic(tagged_topic)
      cards = board.cards.where(topic_id: tagged_topic.id)
      expect(cards.count).to eq(1)
      expect(cards.first.column_id).to eq(col_tagged.id)

      # Remove the tag — topic no longer matches the tagged column
      tagged_topic.tags = []
      tagged_topic.save!

      described_class.sync_topic(tagged_topic)

      expect(board.cards.where(topic_id: tagged_topic.id).count).to eq(0)
    end
  end

  describe ".backfill_board" do
    context "when the board is archived" do
      subject(:result) { described_class.backfill_board(board) }

      fab!(:board) do
        Fabricate(
          :boards_board,
          slug: "archived-board",
          archived: true,
          category_ids: [category.id],
        )
      end
      fab!(:column) { Fabricate(:boards_column, board:, tag_id: tag_a.id) }

      it "preserves archived cards and avoids adding matching topics even with a stale board instance" do
        board.archived = false
        card = Fabricate(:boards_topic_card, board:, column:, topic:)
        Fabricate(:topic, category:, tags: [tag_a])

        result

        expect(board.cards.pluck(:id)).to eq([card.id])
      end
    end

    it "creates cards for matching topics in tagged columns" do
      tagged_topic = Fabricate(:topic, category: category, tags: [tag_a])

      board =
        Boards::Board.create!(
          name: "Backfill Board",
          slug: "backfill-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      column = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

      expect { described_class.backfill_board(board) }.to change { Boards::Card.count }.by(1)

      card = board.cards.where(topic_id: tagged_topic.id).first
      expect(card.column_id).to eq(column.id)
      expect(card.column_changed_at).to be_present
    end

    it "does not auto-create cards in unconstrained columns during backfill" do
      board =
        Boards::Board.create!(
          name: "Backfill Catchall Board",
          slug: "backfill-catchall-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      board.columns.create!(title: "Backlog", position: 0)

      expect { described_class.backfill_board(board) }.not_to change { Boards::Card.count }
    end

    it "does not duplicate cards for topics that already have one" do
      board =
        Boards::Board.create!(
          name: "No Dup Board",
          slug: "no-dup-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      column = board.columns.create!(title: "Backlog", position: 0)

      board.cards.create!(
        topic_id: topic.id,
        card_type: :topic,
        column_id: column.id,
        position: 0,
        created_by_id: admin.id,
      )

      expect { described_class.backfill_board(board) }.not_to change {
        board.cards.where(topic_id: topic.id).count
      }
    end

    it "excludes category definition topics" do
      Fabricate(:topic, category: category, tags: [tag_a])

      board =
        Boards::Board.create!(
          name: "No Defs Board",
          slug: "no-defs-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

      described_class.backfill_board(board)

      carded_topic_ids = board.cards.pluck(:topic_id)
      expect(carded_topic_ids).not_to include(category.topic_id)
    end

    it "discovers topics by column tag" do
      tagged_topic = Fabricate(:topic, tags: [tag_a])

      board =
        Boards::Board.create!(
          name: "Tag Backfill Board",
          slug: "tag-backfill-board",
          tag_ids: [tag_a.id],
          created_by_id: admin.id,
        )
      col = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

      described_class.backfill_board(board)

      card = board.cards.find_by(topic_id: tagged_topic.id)
      expect(card).to be_present
      expect(card.column_id).to eq(col.id)
    end

    it "discovers topics from muted categories" do
      muted_category = Fabricate(:category)
      tagged_topic = Fabricate(:topic, category: muted_category, tags: [tag_a])
      CategoryUser.set_notification_level_for_category(
        Discourse.system_user,
        CategoryUser.notification_levels[:muted],
        muted_category.id,
      )

      board =
        Boards::Board.create!(
          name: "Muted Category Backfill Board",
          slug: "muted-category-backfill-board",
          tag_ids: [tag_a.id],
          created_by_id: admin.id,
        )
      col = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

      described_class.backfill_board(board)

      card = board.cards.find_by(topic_id: tagged_topic.id)
      expect(card).to be_present
      expect(card.column_id).to eq(col.id)
    end

    it "limits the number of topics per column to MAX_CARDS_PER_COLUMN" do
      4.times { Fabricate(:topic, category: category, tags: [tag_a]) }

      board =
        Boards::Board.create!(
          name: "Limit Board",
          slug: "limit-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 3) do
        described_class.backfill_board(board)
      end

      expect(board.cards.count).to be <= 3
    end

    it "evicts oldest topic cards when a column exceeds MAX_CARDS_PER_COLUMN via sync" do
      board =
        Boards::Board.create!(
          name: "Eviction Board",
          slug: "eviction-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      col = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)

      stub_const(Boards::TopicSync, :MAX_CARDS_PER_COLUMN, 3) do
        topics = 4.times.map { Fabricate(:topic, category: category, tags: [tag_a]) }
        topics.each { |t| described_class.sync_topic(t) }

        cards = board.cards.where(column_id: col.id).order(:position)
        expect(cards.count).to eq(3)
        expect(cards.pluck(:topic_id)).to eq(topics.last(3).map(&:id))
      end
    end

    it "does not discover topics when board has no constraints" do
      board =
        Boards::Board.create!(
          name: "No Filter Backfill Board",
          slug: "no-filter-backfill-board",
          created_by_id: admin.id,
        )
      board.columns.create!(title: "Backlog", position: 0)

      expect { described_class.backfill_board(board) }.not_to change { Boards::Card.count }
    end

    it "does not delete existing cards on unconstrained boards" do
      board =
        Boards::Board.create!(
          name: "No Filter Preserve Board",
          slug: "no-filter-preserve-board",
          created_by_id: admin.id,
        )
      column = board.columns.create!(title: "Backlog", position: 0)

      board.cards.create!(
        topic_id: topic.id,
        card_type: :topic,
        column_id: column.id,
        position: 0,
        created_by_id: admin.id,
      )

      expect { described_class.backfill_board(board) }.not_to change { Boards::Card.count }
    end

    it "places a topic in multiple columns when it matches multiple column tags" do
      multi_topic = Fabricate(:topic, category: category, tags: [tag_a, tag_b])

      board =
        Boards::Board.create!(
          name: "Backfill Multi Board",
          slug: "backfill-multi-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
      col_a = board.columns.create!(title: "Alpha", position: 0, tag_id: tag_a.id)
      col_b = board.columns.create!(title: "Beta", position: 1, tag_id: tag_b.id)

      described_class.backfill_board(board)

      cards = board.cards.where(topic_id: multi_topic.id)
      expect(cards.count).to eq(2)
      expect(cards.pluck(:column_id)).to contain_exactly(col_a.id, col_b.id)
    end
  end

  describe "PostCreator integration" do
    it "does not interfere with topic creation" do
      Boards::Board
        .create!(
          name: "Board",
          slug: "post-creator-board",
          category_ids: [category.id],
          created_by_id: admin.id,
        )
        .columns
        .create!(title: "Backlog", position: 0)

      post =
        PostCreator.create!(
          admin,
          title: "A topic created while boards is active",
          raw: "This should succeed without any errors from the plugin.",
          category: category.id,
          archetype: Archetype.default,
        )

      expect(post).to be_persisted
      expect(post.topic).to be_persisted
    end

    it "does not break topic creation when sync raises an error" do
      Boards::TopicSync.stubs(:sync_topic).raises(StandardError.new("sync boom"))

      post =
        PostCreator.create!(
          admin,
          title: "A topic created while sync is broken",
          raw: "This should still succeed despite sync errors.",
          category: category.id,
          archetype: Archetype.default,
        )

      expect(post).to be_persisted
      expect(post.topic).to be_persisted
    end
  end

  it "publishes the refresh to the board's owners at commit" do
    board = Fabricate(:boards_board, category_ids: [category.id], created_by: admin)
    Fabricate(:boards_column, board:, tag: tag_a)
    topic.tags = [tag_a]

    messages =
      MessageBus.track_publish("/boards/#{board.id}") do
        Boards::Card.transaction(requires_new: true) do
          described_class.sync_topic(topic)
          board
            .access_control_lists
            .find_by!(permission: Acl::Permissions::OWNER)
            .update!(allowed_user_ids: [co_owner.id])
        end
      end

    expect(messages.sole.user_ids).to contain_exactly(co_owner.id)
  end

  it "batches placements and updates across matching boards and columns" do
    topic.tags = [tag_a, tag_b]
    board = Fabricate(:boards_board, category_ids: [category.id], created_by: admin)
    Fabricate(:boards_column, board:, tag: tag_a)
    single = track_sql_queries { described_class.sync_topic(topic) }
    expect(board.cards.where(topic:).count).to eq(1)

    3.times do
      other = Fabricate(:boards_board, category_ids: [category.id], created_by: admin)
      Fabricate(:boards_column, board: other, tag: tag_a)
      Fabricate(:boards_column, board: other, tag: tag_b)
    end

    multiple = track_sql_queries { described_class.sync_topic(topic) }
    expect(Boards::Card.where(topic:).count).to eq(7)
    expect(multiple.length).to be <= single.length
  end

  describe ".ensure_topic_retained_in_column!" do
    fab!(:board) { Fabricate(:boards_board, category_ids: [category.id]) }
    fab!(:column) { Fabricate(:boards_column, board:, tag: tag_a) }

    it "breaks ties on topic ID consistently with backfill and pruning" do
      topic.tags = [tag_a]
      newer = Fabricate(:topic, category:, bumped_at: topic.bumped_at)
      newer.tags = [tag_a]
      Fabricate(:boards_topic_card, board:, column:, topic:)
      floater = Fabricate(:boards_card, board:, column:)

      stub_const(described_class, :MAX_CARDS_PER_COLUMN, 1) do
        expect do
          described_class.ensure_topic_retained_in_column!(topic:, column:)
        end.to raise_error(Discourse::InvalidParameters)
        described_class.prune_tagged_column(column)
        expect(column.cards).to contain_exactly(floater)

        described_class.backfill_board(board)
        expect(column.cards.reload).to contain_exactly(floater, have_attributes(topic_id: newer.id))
      end
    end
  end

  describe ".backfill_board with a card moved after planning" do
    subject(:result) { described_class.backfill_board(board) }

    fab!(:board) { Fabricate(:boards_board, category_ids: [category.id]) }
    fab!(:source) { Fabricate(:boards_column, board:, tag: tag_a) }
    fab!(:destination) { Fabricate(:boards_column, board:, tag: tag_b) }
    fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

    before do
      SiteSetting.tagging_enabled = true
      topic.tags = [tag_b]
      allow(described_class).to receive(
        :apply_bulk_changes,
      ).and_wrap_original do |apply, board_ids, **plan|
        card.update!(column: destination)

        apply.call(board_ids, **plan)
      end
    end

    it "preserves the card ID in its new column" do
      result

      expect(board.cards.where(topic:)).to contain_exactly(
        have_attributes(id: card.id, column: destination),
      )
    end
  end

  describe ".sync_topic with a stale topic instance" do
    subject(:result) { described_class.sync_topic(topic_snapshot) }

    fab!(:board) { Fabricate(:boards_board, category_ids: [category.id]) }
    fab!(:source) { Fabricate(:boards_column, board:, tag: tag_a) }
    fab!(:destination) { Fabricate(:boards_column, board:, tag: tag_b) }
    fab!(:card) { Fabricate(:boards_topic_card, board:, column: source, topic:) }

    let(:topic_snapshot) { Topic.find(topic.id) }

    before do
      SiteSetting.tagging_enabled = true
      topic.tags = [tag_a]
    end

    it "reconciles using the latest tags and preserves the moved card" do
      expect(topic_snapshot.tag_ids).to contain_exactly(tag_a.id)
      topic.tags = [tag_b]
      card.update!(column: destination)

      result

      expect(board.cards.where(topic:)).to contain_exactly(
        have_attributes(id: card.id, column: destination),
      )
    end
  end

  describe "reconciling an untagged card outside a matching tagged column's retention limit" do
    fab!(:older_topic) { Fabricate(:topic, category:, tags: [tag_a], bumped_at: 2.days.ago) }
    fab!(:newer_topic) { Fabricate(:topic, category:, tags: [tag_a], bumped_at: 1.day.ago) }
    fab!(:board) { Fabricate(:boards_board, category_ids: [category.id]) }
    fab!(:tagged_column) { Fabricate(:boards_column, board:, tag: tag_a) }
    fab!(:untagged_column) { Fabricate(:boards_column, board:) }
    fab!(:older_card) do
      Fabricate(:boards_topic_card, board:, column: untagged_column, topic: older_topic)
    end
    fab!(:newer_card) do
      Fabricate(:boards_topic_card, board:, column: tagged_column, topic: newer_topic)
    end

    it "allows manual placement outside the cap only on an unfiltered board" do
      stub_const(described_class, :MAX_CARDS_PER_COLUMN, 1) do
        expect(
          described_class.retains_topic_in_column?(topic: older_topic, column: untagged_column),
        ).to eq(false)

        board.update!(category_ids: [])
        expect(
          described_class.retains_topic_in_column?(topic: older_topic, column: untagged_column),
        ).to eq(true)
        described_class.backfill_board(board)
      end

      expect(board.cards).to contain_exactly(older_card, newer_card)
    end

    it "removes the untagged card during backfill" do
      stub_const(described_class, :MAX_CARDS_PER_COLUMN, 1) do
        described_class.backfill_board(board)
      end

      expect(board.cards).to contain_exactly(newer_card)
    end

    it "removes the untagged card during topic sync" do
      stub_const(described_class, :MAX_CARDS_PER_COLUMN, 1) do
        described_class.sync_topic(older_topic)
      end

      expect(board.cards).to contain_exactly(newer_card)
    end
  end

  describe ".sync_topic" do
    subject(:result) { described_class.sync_topic(topic) }

    fab!(:board) do
      Fabricate(:boards_board, slug: "archived-board", archived: true, category_ids: [category.id])
    end
    fab!(:column) { Fabricate(:boards_column, board:, tag_id: tag_a.id) }

    let(:messages) { MessageBus.track_publish("/boards/#{board.id}") { result } }

    it "skips automatic placement in archived boards" do
      topic.tags = [tag_a]

      expect(messages).to be_empty
      expect(board.cards).to be_empty
    end

    it "preserves existing archived cards when a topic stops matching" do
      card = Fabricate(:boards_topic_card, board:, column:, topic:)

      expect(messages).to be_empty
      expect(board.cards.pluck(:id)).to eq([card.id])
    end
  end

  describe ".sync_topic for a capped recency column" do
    subject(:result) { described_class.sync_topic(topic) }

    fab!(:older_topic) { Fabricate(:topic, category:, tags: [tag_a], bumped_at: 3.days.ago) }
    fab!(:recent_topic) { Fabricate(:topic, category:, tags: [tag_a], bumped_at: 1.day.ago) }
    fab!(:board) { Fabricate(:boards_board, category_ids: [category.id]) }
    fab!(:column) { Fabricate(:boards_column, board:, tag: tag_a, default_sort: "recency") }
    fab!(:older_card) do
      Fabricate(:boards_topic_card, board:, column:, topic: older_topic, position: 10)
    end
    fab!(:recent_card) do
      Fabricate(:boards_topic_card, board:, column:, topic: recent_topic, position: 0)
    end

    before { topic.update!(tags: [tag_a], bumped_at: 2.days.ago) }

    it "evicts the least recently bumped topic regardless of card position" do
      stub_const(described_class, :MAX_CARDS_PER_COLUMN, 2) { result }

      expect(column.cards).to contain_exactly(recent_card, have_attributes(topic_id: topic.id))
    end
  end

  describe ".sync_topic after changing the tag on a capped column" do
    subject(:result) { described_class.sync_topic(topic) }

    fab!(:stale_topic) { Fabricate(:topic, category:, tags: [tag_a], bumped_at: 2.days.ago) }
    fab!(:newer_stale_topic) { Fabricate(:topic, category:, tags: [tag_a], bumped_at: 1.day.ago) }
    fab!(:retained_topic) do
      Fabricate(:topic, category:, tags: [tag_a, tag_b], bumped_at: 4.days.ago)
    end
    fab!(:board) { Fabricate(:boards_board, category_ids: [category.id]) }
    fab!(:column) { Fabricate(:boards_column, board:, tag: tag_a) }
    fab!(:stale_card) { Fabricate(:boards_topic_card, board:, column:, topic: stale_topic) }
    fab!(:newer_stale_card) do
      Fabricate(:boards_topic_card, board:, column:, topic: newer_stale_topic)
    end
    fab!(:retained_card) { Fabricate(:boards_topic_card, board:, column:, topic: retained_topic) }

    before do
      topic.update!(tags: [tag_b], bumped_at: 3.days.ago)
      column.update!(tag: tag_b)
    end

    it "removes cards for the old tag and retains the matching card" do
      stub_const(described_class, :MAX_CARDS_PER_COLUMN, 2) { result }

      expect(column.cards).to contain_exactly(retained_card, have_attributes(topic_id: topic.id))
    end
  end

  describe ".sync_topic with an unlisted topic" do
    fab!(:board) { Fabricate(:boards_board, slug: "unlisted-board", category_ids: [category.id]) }
    fab!(:column) { Fabricate(:boards_column, board:, tag_id: tag_a.id) }

    before { topic.tags = [tag_a] }

    it "does not create a card" do
      topic.update_columns(visible: false)

      expect { described_class.sync_topic(topic) }.not_to change { board.cards.count }
    end

    it "removes the card when the topic gets unlisted and adds it back when it gets listed" do
      described_class.sync_topic(topic)
      expect(board.cards.pluck(:topic_id)).to eq([topic.id])

      topic.update_status("visible", false, admin)
      expect(board.cards.reload).to be_empty

      topic.update_status("visible", true, admin)
      expect(board.cards.reload.pluck(:topic_id)).to eq([topic.id])
    end

    it "keeps a manually placed card in an untagged column, same as the backfill" do
      untagged_column = Fabricate(:boards_column, board:, tag_id: nil)
      topic.tags = []
      card = Fabricate(:boards_topic_card, board:, column: untagged_column, topic:)
      topic.update_columns(visible: false)

      described_class.sync_topic(topic)
      expect(board.cards.pluck(:id)).to eq([card.id])

      described_class.backfill_board(board)
      expect(board.cards.reload.pluck(:id)).to eq([card.id])
    end
  end

  describe ".remove_topic" do
    subject(:result) { described_class.remove_topic(topic.id) }

    fab!(:board) { Fabricate(:boards_board, slug: "archived-board", archived: true) }
    fab!(:card) { Fabricate(:boards_topic_card, board:, topic:) }

    let(:messages) { MessageBus.track_publish("/boards/#{board.id}") { result } }

    it "preserves the archived card without publishing a removal" do
      expect(messages).to be_empty
      expect(board.cards.pluck(:id)).to eq([card.id])
    end
  end
end
