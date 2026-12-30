# frozen_string_literal: true

RSpec.describe Boards::Action::SelectColumnConstraintFix do
  describe ".call" do
    subject(:fix) { described_class.call(topic:, column:, guardian: acting_user.guardian) }

    fab!(:acting_user, :admin)
    fab!(:board, :boards_board)
    fab!(:column) { Fabricate(:boards_column, board:) }
    fab!(:category)
    fab!(:topic) { Fabricate(:topic, category:) }

    before do
      enable_current_plugin
      SiteSetting.tagging_enabled = true
    end

    it "keeps the current category when the column would move the topic off the board" do
      board.update!(category_ids: [Fabricate(:category).id, category.id])
      column.update!(move_to_category: Fabricate(:category))

      expect(fix).to eq(category_id: category.id)
    end

    it "skips a category that would filter out the destination tag" do
      tag = Fabricate(:tag)
      restricted =
        Fabricate(:category, allowed_tags: [Fabricate(:tag).name], allow_global_tags: false)
      alternative = Fabricate(:category)
      board.update!(category_ids: [restricted.id, alternative.id])
      column.update!(tag:)

      expect(fix).to eq(category_id: alternative.id)
      expect(topic.reload.category).to eq(category)
      expect(topic.tags).to be_empty
    end

    it "skips a tag whose mandatory parent would place the topic in a sibling column" do
      parent = Fabricate(:tag)
      dependent = Fabricate(:tag, name: "a-dependent")
      eligible = Fabricate(:tag, name: "b-eligible")
      Fabricate(:tag_group, parent_tag_id: parent.id, tags: [dependent])
      Fabricate(:boards_column, board:, tag: parent)
      board.update!(tag_ids: [dependent.id, eligible.id])

      expect(fix).to eq(tag_names: [eligible.name])
    end

    it "chooses a category the configured assignee can see" do
      skip("requires discourse-assign") unless defined?(Assignment)

      group = Fabricate(:group)
      assignee = Fabricate(:user)
      group.add(assignee)
      SiteSetting.assign_enabled = true
      SiteSetting.assign_allowed_on_groups = group.id
      hidden = Fabricate(:private_category, group: Fabricate(:group))
      visible = Fabricate(:category)
      board.update!(category_ids: [hidden.id, visible.id])
      column.update!(move_to_assigned: assignee.username)

      expect(fix).to eq(category_id: visible.id)
    end

    it "refuses a category the actor cannot see" do
      SiteSetting.suppress_secured_categories_from_admin = true
      hidden = Fabricate(:private_category, group: Fabricate(:group))
      board.update!(category_ids: [hidden.id])

      expect(fix).to be_nil
    end

    context "when the editor cannot assign topics" do
      fab!(:acting_user, :trust_level_4)

      it "keeps an eligible active assignee when choosing between categories" do
        skip("requires discourse-assign") unless defined?(Assignment)

        SiteSetting.assign_enabled = true
        SiteSetting.assign_allowed_on_groups = ""
        assignee = Fabricate(:admin)
        Fabricate(:topic_assignment, topic:, assigned_to: assignee)
        first = Fabricate(:category)
        board.update!(category_ids: [first.id, Fabricate(:category).id])
        column.update!(move_to_assigned: assignee.username)

        expect(fix).to eq(category_id: first.id)
      end
    end
  end
end
