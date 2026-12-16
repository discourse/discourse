# frozen_string_literal: true

RSpec.describe Boards::Board do
  before { enable_current_plugin }

  describe "description" do
    it "cooks markdown links into the cooked description" do
      board =
        described_class.create!(
          name: "B",
          slug: "b",
          description_raw: "See [the guide](https://example.com/guide)",
        )

      link = Nokogiri::HTML5.fragment(board.description_cooked).at_css("a")
      expect(link["href"]).to eq("https://example.com/guide")
      expect(link.text).to eq("the guide")
    end

    it "strips unsafe HTML" do
      board =
        described_class.create!(
          name: "B",
          slug: "b",
          description_raw: "<a href=\"javascript:alert(1)\">x</a><script>alert(1)</script>",
        )

      expect(board.description_cooked).not_to include("<script")
      expect(board.description_cooked).not_to include("javascript:")
    end

    it "preserves leading indentation" do
      board = described_class.create!(name: "B", slug: "b", description_raw: "    some_code()")

      expect(board.description_raw).to eq("    some_code()")
      expect(board.description_cooked).to include("<code>")
    end

    it "clears both fields when the description is blank" do
      board = described_class.create!(name: "B", slug: "b", description_raw: "Hello")

      board.update!(description_raw: "   ")

      expect(board.description_raw).to be_nil
      expect(board.description_cooked).to be_nil
    end

    it "limits the description length" do
      board =
        described_class.new(
          name: "B",
          slug: "b",
          description_raw: "a" * (described_class::MAX_DESCRIPTION_LENGTH + 1),
        )

      expect(board).not_to be_valid
    end
  end

  describe "#topic_matches?" do
    fab!(:category)
    fab!(:tag)

    it "matches topic by category_ids" do
      board = described_class.create!(name: "B", slug: "b", category_ids: [category.id])
      topic = Fabricate(:topic, category: category)

      expect(board.topic_matches?(topic)).to eq(true)
    end

    it "does not match topic in different category" do
      board = described_class.create!(name: "B", slug: "b", category_ids: [category.id])
      topic = Fabricate(:topic, category: Fabricate(:category))

      expect(board.topic_matches?(topic)).to eq(false)
    end

    it "matches topic by tag_ids" do
      board = described_class.create!(name: "B", slug: "b", tag_ids: [tag.id])
      topic = Fabricate(:topic, tags: [tag])

      expect(board.topic_matches?(topic)).to eq(true)
    end

    it "does not match topic without required tags" do
      board = described_class.create!(name: "B", slug: "b", tag_ids: [tag.id])
      topic = Fabricate(:topic)

      expect(board.topic_matches?(topic)).to eq(false)
    end

    it "requires both category and tag match when both are set" do
      board =
        described_class.create!(
          name: "B",
          slug: "b",
          category_ids: [category.id],
          tag_ids: [tag.id],
        )
      topic_with_both = Fabricate(:topic, category: category, tags: [tag])
      topic_category_only = Fabricate(:topic, category: category)
      topic_tag_only = Fabricate(:topic, tags: [tag])

      expect(board.topic_matches?(topic_with_both)).to eq(true)
      expect(board.topic_matches?(topic_category_only)).to eq(false)
      expect(board.topic_matches?(topic_tag_only)).to eq(false)
    end

    it "returns false when both category_ids and tag_ids are empty" do
      board = described_class.create!(name: "B", slug: "b")
      topic = Fabricate(:topic)

      expect(board.topic_matches?(topic)).to eq(false)
    end
  end

  describe "#tags and #categories" do
    fab!(:category_a) { Fabricate(:category, name: "alpha-cat") }
    fab!(:category_b) { Fabricate(:category, name: "beta-cat") }
    fab!(:tag_a) { Fabricate(:tag, name: "alpha") }
    fab!(:tag_b) { Fabricate(:tag, name: "beta") }

    it "returns tags ordered by name" do
      board = described_class.create!(name: "B", slug: "b", tag_ids: [tag_b.id, tag_a.id])

      expect(board.tags).to eq([tag_a, tag_b])
    end

    it "returns categories ordered by name" do
      board =
        described_class.create!(name: "B", slug: "b", category_ids: [category_b.id, category_a.id])

      expect(board.categories).to eq([category_a, category_b])
    end

    it "returns empty arrays when nothing is set" do
      board = described_class.create!(name: "B", slug: "b")

      expect(board.tags).to eq([])
      expect(board.categories).to eq([])
    end

    it "memoizes the result so repeated access does not requery" do
      board = described_class.create!(name: "B", slug: "b", tag_ids: [tag_a.id])
      board.tags

      queries = track_sql_queries { 5.times { board.tags } }
      expect(queries).to be_empty
    end

    it "resets memoization on reload" do
      board = described_class.create!(name: "B", slug: "b", tag_ids: [tag_a.id])
      expect(board.tags).to eq([tag_a])

      board.update!(tag_ids: [tag_b.id])
      board.reload

      expect(board.tags).to eq([tag_b])
    end
  end

  describe ".preload_tags and .preload_categories" do
    fab!(:tag_a) { Fabricate(:tag, name: "alpha") }
    fab!(:tag_b) { Fabricate(:tag, name: "beta") }
    fab!(:category_a) { Fabricate(:category, name: "alpha-cat") }
    fab!(:category_b) { Fabricate(:category, name: "beta-cat") }

    it "preloads tags for many boards in a single query" do
      board_a = described_class.create!(name: "A", slug: "a", tag_ids: [tag_a.id])
      board_b = described_class.create!(name: "B", slug: "b", tag_ids: [tag_a.id, tag_b.id])

      boards = [board_a, board_b]
      described_class.preload_tags(boards)

      queries = track_sql_queries { boards.each(&:tags) }
      expect(queries).to be_empty
      expect(board_a.tags).to eq([tag_a])
      expect(board_b.tags).to eq([tag_a, tag_b])
    end

    it "preloads categories for many boards in a single query" do
      board_a = described_class.create!(name: "A", slug: "a", category_ids: [category_a.id])
      board_b =
        described_class.create!(name: "B", slug: "b", category_ids: [category_a.id, category_b.id])

      boards = [board_a, board_b]
      described_class.preload_categories(boards)

      queries = track_sql_queries { boards.each(&:categories) }
      expect(queries).to be_empty
      expect(board_a.categories).to eq([category_a])
      expect(board_b.categories).to eq([category_a, category_b])
    end

    it "handles empty input and boards without ids" do
      expect(described_class.preload_tags([])).to eq([])

      board = described_class.create!(name: "B", slug: "b")
      described_class.preload_tags([board])
      described_class.preload_categories([board])

      expect(board.tags).to eq([])
      expect(board.categories).to eq([])
    end
  end

  describe "#all_matching_columns" do
    fab!(:category)
    fab!(:tag_a) { Fabricate(:tag, name: "alpha") }
    fab!(:tag_b) { Fabricate(:tag, name: "beta") }

    it "matches columns by tag_id" do
      board = described_class.create!(name: "B", slug: "b", category_ids: [category.id])
      col_a = board.columns.create!(title: "A", position: 0, tag_id: tag_a.id)
      col_b = board.columns.create!(title: "B", position: 1, tag_id: tag_b.id)

      topic = Fabricate(:topic, category: category, tags: [tag_a])
      expect(board.all_matching_columns(topic)).to eq([col_a])

      topic2 = Fabricate(:topic, category: category, tags: [tag_a, tag_b])
      expect(board.all_matching_columns(topic2)).to contain_exactly(col_a, col_b)
    end

    it "does not include unconstrained columns in matching results" do
      board = described_class.create!(name: "B", slug: "b", category_ids: [category.id])
      board.columns.create!(title: "Catch", position: 0, tag_id: nil)
      col_a = board.columns.create!(title: "A", position: 1, tag_id: tag_a.id)

      topic = Fabricate(:topic, category: category, tags: [tag_a])
      expect(board.all_matching_columns(topic)).to eq([col_a])

      topic2 = Fabricate(:topic, category: category)
      expect(board.all_matching_columns(topic2)).to eq([])
    end
  end

  describe "can_be_oneboxed?" do
    fab!(:boards_board)

    context "when the site is login_required" do
      before { SiteSetting.login_required = true }

      it "returns true for boards viewable by logged in users" do
        Fabricate(
          :access_control_list_with_groups,
          target: boards_board,
          permission: "view",
          group_ids: [Group::AUTO_GROUPS[:logged_in_users]],
        )
        boards_board.reload

        expect(boards_board.can_be_oneboxed?).to eq(true)
      end

      it "returns false for boards not viewable by anonymous users" do
        expect(boards_board.can_be_oneboxed?).to eq(false)
      end
    end

    context "when the site is not login_required" do
      before { SiteSetting.login_required = false }

      it "returns true for boards viewable by anonymous users" do
        Fabricate(
          :access_control_list_with_groups,
          target: boards_board,
          permission: "view",
          group_ids: [Group::AUTO_GROUPS[:anonymous_users]],
        )
        boards_board.reload

        expect(boards_board.can_be_oneboxed?).to eq(true)
      end

      it "returns false for boards not viewable by anonymous users" do
        expect(boards_board.can_be_oneboxed?).to eq(false)
      end
    end
  end

  describe ".banned_acl" do
    it "bans the everyone pseudogroup for every permission" do
      %w[view edit manage].each do |permission|
        acl = { type: :group, id: Group::AUTO_GROUPS[:everyone], permission: permission }

        expect(described_class.acl_is_banned?(acl)).to eq(true)
      end
    end

    it "allows the logged_in_users pseudogroup to view" do
      acl = { type: :group, id: Group::AUTO_GROUPS[:logged_in_users], permission: "view" }

      expect(described_class.acl_is_banned?(acl)).to eq(false)
    end
  end

  describe "#archive_slug" do
    fab!(:board) { Fabricate(:boards_board, slug: "roadmap") }

    it "finds the first available dated suffix" do
      Fabricate(:boards_board, slug: "roadmap-archived-20260910")
      Fabricate(:boards_board, slug: "roadmap-archived-20260910-2")

      expect(board.archive_slug(Date.new(2026, 9, 10))).to eq("roadmap-archived-20260910-3")
    end
  end

  describe "#old_slug_used?" do
    fab!(:board) do
      Fabricate(:boards_board, slug: "archived-board", archived: true, original_slug: "roadmap")
    end

    it "reports whether another board has claimed the original slug" do
      expect(board.old_slug_used?).to eq(false)

      Fabricate(:boards_board, slug: board.original_slug)

      expect(board.old_slug_used?).to eq(true)
    end

    it "does not report an open board as having lost its slug" do
      board.update!(archived: false, original_slug: nil)

      expect(board.old_slug_used?).to eq(false)
    end
  end

  describe "labels" do
    fab!(:board, :boards_board)
    fab!(:urgent) { Fabricate(:tag, name: "urgent") }
    fab!(:blocked) { Fabricate(:tag, name: "blocked") }

    def label(tag, color: "94C748", text: nil)
      { "tag_id" => tag.id, "color" => color, "text" => text }
    end

    it "normalizes each label to tag id, bare color and text" do
      board.update!(
        labels: [
          { tag_id: urgent.id.to_s, color: " #F87168 ", text: "  Hot  ", extra: "dropped" },
          { "tag_id" => blocked.id, "color" => "abc", "text" => "   " },
        ],
      )

      expect(board.reload.labels).to eq(
        [
          { "tag_id" => urgent.id, "color" => "F87168", "text" => "Hot" },
          { "tag_id" => blocked.id, "color" => "abc", "text" => nil },
        ],
      )
    end

    it "treats a non-array as no labels" do
      board.update!(labels: { "tag_id" => urgent.id })

      expect(board.reload.labels).to eq([])
    end

    it "lists the labelled tag ids in order" do
      board.update!(labels: [label(blocked), label(urgent)])

      expect(board.label_tag_ids).to eq([blocked.id, urgent.id])
    end

    it "rejects more than the maximum number of labels" do
      tags = Fabricate.times(described_class::MAX_LABELS + 1, :tag)
      board.labels = tags.map { |tag| label(tag) }

      expect(board).not_to be_valid
      expect(board.errors[:base]).to include(
        I18n.t("boards.errors.too_many_labels", count: described_class::MAX_LABELS),
      )
    end

    it "rejects two labels for the same tag" do
      board.labels = [label(urgent), label(urgent, color: "FCA700")]

      expect(board).not_to be_valid
      expect(board.errors[:base]).to include(I18n.t("boards.errors.duplicate_label_tag"))
    end

    it "rejects a label for a tag that doesn't exist" do
      board.labels = [{ "tag_id" => -1, "color" => "94C748" }]

      expect(board).not_to be_valid
      expect(board.errors[:base]).to include(I18n.t("boards.errors.unknown_tag_ids", tag_ids: "-1"))
    end

    it "rejects a color that isn't a hex" do
      board.labels = [label(urgent, color: "red")]

      expect(board).not_to be_valid
      expect(board.errors[:base]).to include(I18n.t("boards.errors.invalid_label_color"))
    end

    it "rejects label text over the maximum length" do
      board.labels = [label(urgent, text: "a" * (described_class::MAX_LABEL_TEXT_LENGTH + 1))]

      expect(board).not_to be_valid
      expect(board.errors[:base]).to include(
        I18n.t("boards.errors.label_text_too_long", count: described_class::MAX_LABEL_TEXT_LENGTH),
      )
    end

    it "accepts label text at the maximum length" do
      board.labels = [label(urgent, text: "a" * described_class::MAX_LABEL_TEXT_LENGTH)]

      expect(board).to be_valid
    end

    it "skips label validation when the labels are unchanged" do
      board.update!(labels: [label(urgent)])
      urgent.destroy!

      board.reload.update!(name: "Renamed")

      expect(board.reload.name).to eq("Renamed")
      expect(board.labels).to eq([label(urgent)])
    end
  end
end
