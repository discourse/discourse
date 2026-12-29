# frozen_string_literal: true

RSpec.describe DiscourseWorkflows::Nodes::MoveCardToColumn::V1 do
  fab!(:admin)
  fab!(:board) { Fabricate(:boards_board, created_by: admin) }
  fab!(:source_tag, :tag)
  fab!(:destination_tag, :tag)
  fab!(:ordinary_tag, :tag)
  fab!(:source) { Fabricate(:boards_column, board:, tag: source_tag) }
  fab!(:destination) { Fabricate(:boards_column, board:, tag: destination_tag) }
  fab!(:untagged) { Fabricate(:boards_column, board:) }
  fab!(:topic) { Fabricate(:topic_with_op, tags: [ordinary_tag]) }

  let(:sandbox) { DiscourseWorkflows::JsSandbox.new({ "$json" => {} }) }

  before do
    SiteSetting.enable_discourse_workflows = true
    SiteSetting.boards_enabled = true
    SiteSetting.tagging_enabled = true
  end

  after { sandbox.dispose }

  def execute_node(**params)
    execute_node_items(**params).sole.fetch("json")
  end

  def execute_node_items(input_items: [{ "json" => {} }], node_settings: {}, **params)
    configuration = {
      board_id: board.id,
      column_id: destination.id,
      actor_username: admin.username,
    }.merge(params).stringify_keys
    resolver = DiscourseWorkflows::ExpressionResolver.new({ "$json" => {} }, sandbox:)
    context =
      DiscourseWorkflows::Executor::NodeExecutionContext.new(
        input_items:,
        node_settings:,
        user: admin,
        resolver:,
        parameters: configuration,
        property_schema: described_class.property_schema,
      )
    described_class.new(parameters: configuration).execute(context).sole
  end

  it "registers a per-item action available with Boards" do
    expect(described_class.identifier).to eq("action:move_card_to_column")
    expect(described_class.description).to include(
      group: "discourse_actions",
      defaults: {
        icon: "arrow-right",
        color: "light-green",
      },
      capabilities: {
        run_scope: "per_item",
      },
    )
    expect(DiscourseWorkflows::PropertySchemaValidator.validate_node(described_class)).to be_empty
    expect(described_class).to be_available
    SiteSetting.boards_enabled = false
    expect(described_class).not_to be_available
  end

  describe ".load_options_context" do
    def load_options(method, guardian: admin.guardian, board_id: nil, filter: nil)
      described_class.load_options_context(
        DiscourseWorkflows::LoadOptionsContext.new(
          method_name: method,
          guardian:,
          parameters: {
            board_id:,
          },
          filter:,
        ),
      )
    end

    it "lists open boards the configuring user can write to" do
      writer = Fabricate(:user)
      Fabricate(:access_control_list_with_users, target: board, permission: "edit", users: [writer])
      Fabricate(:boards_board, created_by: writer, slug: "archived-project", archived: true)
      Fabricate(:boards_board)

      expect(load_options("boards", guardian: writer.guardian)).to eq(
        [{ id: board.id, name: board.unicode_name }],
      )
    end

    it "filters columns within the selected board" do
      destination.update!(title: "In progress")
      Fabricate(:boards_column, title: destination.title)

      expect(load_options("columns", board_id: board.id.to_s, filter: "PROGRESS")).to eq(
        [{ id: destination.id, name: destination.unicode_title }],
      )
    end

    it "resolves saved selections by ID even when the label does not contain the ID" do
      board.update!(name: "Editorial")
      destination.update!(title: "Review")
      expect(load_options("boards", filter: board.id.to_s)).to include(
        { id: board.id, name: "Editorial" },
      )
      expect(load_options("columns", board_id: board.id, filter: destination.id.to_s)).to include(
        { id: destination.id, name: "Review" },
      )
    end

    it "does not offer boards or columns to a silenced editor" do
      writer = Fabricate(:user, silenced_till: 1.day.from_now)
      Fabricate(:access_control_list_with_users, target: board, permission: "edit", users: [writer])
      expect(load_options("boards", guardian: writer.guardian)).to be_empty
      expect(load_options("columns", board_id: board.id, guardian: writer.guardian)).to be_empty
    end

    it "returns no columns for an unset, dynamic, or inaccessible board" do
      expect(load_options("columns")).to be_empty
      expect(load_options("columns", board_id: "={{ $json.board_id }}")).to be_empty
      expect(
        load_options("columns", board_id: board.id, guardian: Fabricate(:user).guardian),
      ).to be_empty
    end
  end

  it "resolves dynamic board and column IDs when it runs" do
    output =
      execute_node(
        topic_id: topic.id,
        board_id: "={{ #{board.id} }}",
        column_id: "={{ #{destination.id} }}",
      )

    expect(output).to include("board_id" => board.id, "column_id" => destination.id)
  end

  it "shows only the selected source ID and preserves visibility for legacy saved IDs" do
    schema = described_class.property_schema.slice(:card_id, :topic_id)
    visible_ids = ->(configuration) do
      schema.keys.select do |name|
        DiscourseWorkflows::Schema.visible?(schema[name][:display_options], configuration)
      end
    end

    expect(visible_ids.call({})).to eq([:topic_id])
    expect(visible_ids.call("source_type" => "card", "topic_id" => topic.id)).to eq([:card_id])
    expect(visible_ids.call("source_type" => "topic", "card_id" => 1)).to eq([:topic_id])
    expect(visible_ids.call("card_id" => 1)).to eq([:card_id])
    expect(visible_ids.call("topic_id" => "={{ $json.id }}")).to eq([:topic_id])
  end

  it "requires a topic ID by default and accepts a saved card ID without a source type" do
    card = Fabricate(:boards_card, column: source)
    parameters = { "board_id" => board.id, "column_id" => destination.id }
    node = { "type" => described_class.identifier, "parameters" => parameters }

    expect(DiscourseWorkflows::NodeIssues.for_node(node, described_class)).to contain_exactly(
      { path: "topic_id", name: "topic_id", message: "required" },
    )
    expect(
      DiscourseWorkflows::NodeIssues.for_node(
        node.merge("parameters" => parameters.merge("card_id" => card.id)),
        described_class,
      ),
    ).to be_empty
  end

  it "moves the selected card and ignores a saved topic ID" do
    card = Fabricate(:boards_card, column: source)

    output = execute_node(source_type: "card", card_id: "={{ #{card.id} }}", topic_id: topic.id)

    expect(output).to include("card_id" => card.id, "column_id" => destination.id)
  end

  it "moves the selected topic and ignores a saved card ID" do
    card = Fabricate(:boards_card, column: source)

    output = execute_node(source_type: "topic", topic_id: "={{ #{topic.id} }}", card_id: card.id)

    expect(output).to include("topic_id" => topic.id, "column_id" => destination.id)
    expect(card.reload.column).to eq(source)
  end

  it "preserves successful output on both sides of a failed input when continuing on error" do
    first_card = Fabricate(:boards_card, column: source)
    last_card = Fabricate(:boards_card, column: source)
    input_items = [first_card.id, 0, last_card.id].map { |id| { "json" => { "card_id" => id } } }

    first, failed, last =
      execute_node_items(
        input_items:,
        card_id: "={{ $json.card_id }}",
        node_settings: {
          "onError" => "continueErrorOutput",
        },
      )

    expect(first).to include(
      "json" => include("card_id" => first_card.id, "changed" => true),
      "pairedItem" => {
        "item" => 0,
      },
    )
    expect(failed).to include(
      DiscourseWorkflows::Item::FAILED_KEY => true,
      "pairedItem" => {
        "item" => 1,
      },
    )
    expect(last).to include(
      "json" => include("card_id" => last_card.id, "changed" => true),
      "pairedItem" => {
        "item" => 2,
      },
    )
    expect(destination.cards).to contain_exactly(first_card, last_card)
  end

  it "rejects a failed constraint fix expression before moving that item" do
    failed_card = Fabricate(:boards_card, column: source)
    moved_card = Fabricate(:boards_card, column: source)

    failed, moved =
      execute_node_items(
        input_items: [
          { "json" => { "card_id" => failed_card.id, "repair" => nil } },
          { "json" => { "card_id" => moved_card.id, "repair" => { "enabled" => false } } },
        ],
        node_settings: {
          "onError" => "continueErrorOutput",
        },
        card_id: "={{ $json.card_id }}",
        constraint_fix: "={{ $json.repair.enabled }}",
      )

    expect(failed).to include(
      DiscourseWorkflows::Item::FAILED_KEY => true,
      "pairedItem" => {
        "item" => 0,
      },
    )
    expect(moved).to include("json" => include("card_id" => moved_card.id, "changed" => true))
    expect(failed_card.reload.column).to eq(source)
    expect(moved_card.reload.column).to eq(destination)
  end

  it "adds a topic to the board and applies the destination tag" do
    output = execute_node(topic_id: topic.id)

    expect(destination.cards.sole.id).to eq(output.fetch("card_id"))
    expect(topic.reload.tags).to contain_exactly(destination_tag, ordinary_tag)
    expect(output).to include("topic_id" => topic.id, "changed" => true)
    expect(output).to match_node_output_schema(described_class)
  end

  it "moves an existing topic card in place and emits a move event once" do
    topic.tags << source_tag
    card = Fabricate(:boards_topic_card, column: source, topic: topic)

    events =
      DiscourseEvent.track_events(:boards_card_moved) do
        expect(execute_node(topic_id: topic.id)).to include("card_id" => card.id, "changed" => true)
        position = card.reload.position
        expect(execute_node(topic_id: topic.id)).to include("changed" => false)
        expect(card.reload.position).to eq(position)
      end

    expect(events.size).to eq(1)
    expect(card.column).to eq(destination)
    expect(board.cards.where(topic: topic)).to contain_exactly(card)
    expect(topic.reload.tags).to contain_exactly(destination_tag, ordinary_tag)
  end

  it "clears column tags when adding a topic to an untagged column" do
    topic.tags << source_tag

    execute_node(topic_id: topic.id, column_id: untagged.id)

    expect(untagged.cards.sole.topic).to eq(topic)
    expect(topic.reload.tags).to contain_exactly(ordinary_tag)
  end

  it "fixes a category mismatch only when requested, even for an unconfigured column" do
    other_category = Fabricate(:category)
    board.update!(category_ids: [other_category.id])

    expect { execute_node(topic_id: topic.id, column_id: untagged.id) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /does not match the board/,
    )
    expect(untagged.cards).to be_empty

    execute_node(topic_id: topic.id, column_id: untagged.id, constraint_fix: true)

    expect(topic.reload.category).to eq(other_category)
    expect(untagged.cards.sole.topic).to eq(topic)
  end

  it "keeps an allowed parent tag even when it also identifies a sibling column" do
    other_parent = Fabricate(:tag)
    Fabricate(:tag_group, tags: [source_tag, other_parent], one_per_topic: true)
    Fabricate(:tag_group, tags: [destination_tag], parent_tag_id: source_tag.id)
    Fabricate(:tag_group, tags: [destination_tag], parent_tag_id: other_parent.id)
    board.update!(tag_ids: [source_tag.id])

    execute_node(topic_id: topic.id, constraint_fix: true)

    expect(topic.reload.tags).to contain_exactly(ordinary_tag, destination_tag, source_tag)
  end

  it "adds a board tag that will survive the move when constraint fixes are enabled" do
    board_tag = Fabricate(:tag)
    board.update!(tag_ids: [source_tag.id, board_tag.id])
    topic.tags << source_tag
    card = Fabricate(:boards_topic_card, column: source, topic:)

    output = execute_node(card_id: card.id, constraint_fix: true)

    expect(output).to include("card_id" => card.id, "changed" => true)
    expect(card.reload.column).to eq(destination)
    expect(topic.reload.tags).to contain_exactly(destination_tag, board_tag, ordinary_tag)
  end

  it "can add a board tag restricted to the column's configured category" do
    board_tag = Fabricate(:tag)
    category = Fabricate(:category, allowed_tags: [board_tag.name], allow_global_tags: true)
    board.update!(tag_ids: [board_tag.id], category_ids: [category.id])
    untagged.update!(move_to_category: category)

    execute_node(topic_id: topic.id, column_id: untagged.id, constraint_fix: true)

    expect(topic.reload.category).to eq(category)
    expect(topic.tags).to include(board_tag)
    expect(untagged.cards.sole.topic).to eq(topic)
  end

  it "rolls back a category fix when no board tag can survive the move" do
    category = Fabricate(:category)
    board.update!(tag_ids: [source_tag.id], category_ids: [category.id])
    original_category = topic.category

    expect do
      execute_node(topic_id: topic.id, column_id: untagged.id, constraint_fix: true)
    end.to raise_error(DiscourseWorkflows::NodeError, /does not match the board/)

    expect(topic.reload.category).to eq(original_category)
    expect(untagged.cards).to be_empty
  end

  it "adds an already compliant topic to an unconfigured column without requiring topic edit access" do
    writer = Fabricate(:user)
    Fabricate(:access_control_list_with_users, target: board, permission: "edit", users: [writer])
    board.update!(category_ids: [topic.category_id])

    output =
      execute_node(topic_id: topic.id, column_id: untagged.id, actor_username: writer.username)

    expect(untagged.cards.sole.id).to eq(output.fetch("card_id"))
  end

  it "moves a loose card by ID and reconciles its tags" do
    card = Fabricate(:boards_card, column: source, tag_ids: [source_tag.id, ordinary_tag.id])

    output = execute_node(card_id: card.id)

    expect(card.reload.column).to eq(destination)
    expect(card.tag_ids).to contain_exactly(destination_tag.id, ordinary_tag.id)
    expect(output).to include("topic" => nil, "changed" => true)
    expect(output).to match_node_output_schema(described_class)
  end

  it "requires a single source ID and scopes the card and column to the board" do
    foreign_card = Fabricate(:boards_card)

    expect { execute_node }.to raise_error(DiscourseWorkflows::NodeError, /either a card ID/)
    expect { execute_node(topic_id: topic.id, card_id: foreign_card.id) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /either a card ID/,
    )
    expect { execute_node(card_id: foreign_card.id) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /Could not find/,
    )
    expect { execute_node(topic_id: topic.id, column_id: foreign_card.column_id) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /Could not find/,
    )
  end

  it "explains why an unlisted topic cannot go into a tagged column" do
    topic.update!(visible: false)
    expect { execute_node(topic_id: topic.id) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /Unlisted topics/,
    )
  end

  it "requires the actor to have write access to the board" do
    actor = Fabricate(:user)
    Fabricate(:access_control_list_with_users, target: board, permission: "view", users: [actor])

    expect { execute_node(topic_id: topic.id, actor_username: actor.username) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /does not have permission/,
    )
  end

  it "requires a card ID when the topic has several possible source cards" do
    Fabricate(:boards_topic_card, column: source, topic: topic)
    Fabricate(:boards_topic_card, column: untagged, topic: topic)

    expect { execute_node(topic_id: topic.id) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /multiple cards/,
    )
  end

  it "rolls back a move when the topic cannot acquire the required column tag" do
    card = Fabricate(:boards_topic_card, column: source, topic: topic)
    SiteSetting.tagging_enabled = false

    expect { execute_node(card_id: card.id) }.to raise_error(
      DiscourseWorkflows::NodeError,
      /apply the column/,
    )
    expect(card.reload.column).to eq(source)
    expect(Boards::CardHistory.where(card:)).to be_empty
  end
end
