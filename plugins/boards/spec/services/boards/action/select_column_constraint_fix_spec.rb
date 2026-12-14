# frozen_string_literal: true

RSpec.describe Boards::Action::SelectColumnConstraintFix do
  describe ".call" do
    subject(:fix) do
      described_class.call(
        topic:,
        column:,
        categories_needed:,
        tags_needed:,
        guardian: acting_user.guardian,
      )
    end

    fab!(:acting_user, :user)
    fab!(:board, :boards_board)
    fab!(:column) { Fabricate(:boards_column, board:) }
    fab!(:topic)

    let(:categories_needed) { [] }
    let(:tags_needed) { [] }

    before { enable_current_plugin }

    context "without constraint mismatches" do
      it { is_expected.to eq({}) }
    end

    context "when several categories are offered" do
      fab!(:acting_user, :moderator)
      fab!(:first_public_category, :category)
      fab!(:second_public_category, :category)
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }

      let(:categories_needed) do
        [private_category.id, second_public_category.id, first_public_category.id]
      end

      it "selects the first category the actor can move the topic to" do
        expect(fix).to eq("category_id" => second_public_category.id)
      end
    end

    context "when the only offered category is inaccessible" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }

      let(:categories_needed) { [private_category.id] }

      it { is_expected.to be_nil }
    end

    context "when an offered category is hidden from the administrator" do
      fab!(:acting_user, :admin)
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:public_category, :category)

      let(:categories_needed) { [private_category.id, public_category.id] }

      before { SiteSetting.suppress_secured_categories_from_admin = true }

      it "selects the visible category" do
        expect(fix).to eq("category_id" => public_category.id)
      end
    end

    context "when Uncategorized is disabled and offered before another category" do
      fab!(:acting_user, :admin)
      fab!(:original_category, :category)
      fab!(:public_category, :category)
      fab!(:topic) { Fabricate(:topic, category: original_category) }

      let(:categories_needed) { [SiteSetting.uncategorized_category_id, public_category.id] }

      before { SiteSetting.allow_uncategorized_topics = false }

      it "selects the next category" do
        expect(fix).to eq("category_id" => public_category.id)
      end
    end

    context "when the topic's current category is read-only for the board editor" do
      fab!(:read_group, :group)
      fab!(:current_category) do
        Fabricate(
          :private_category,
          group: read_group,
          permission_type: CategoryGroup.permission_types[:readonly],
        )
      end
      fab!(:configured_category, :category)
      fab!(:topic) { Fabricate(:topic, category: current_category) }
      fab!(:board) { Fabricate(:boards_board, created_by: acting_user) }

      let(:categories_needed) { [current_category.id] }

      before do
        read_group.add(acting_user)
        board.update!(category_ids: [current_category.id])
        column.update!(move_to_category: configured_category)
      end

      it "chooses the topic's current category as an override" do
        expect(acting_user.guardian.can_see?(topic)).to be(true)
        expect(acting_user.guardian.can_move_topic_to_category?(current_category)).to be(false)

        expect(fix).to eq("category_id" => current_category.id)
      end
    end

    context "when multiple tags are offered, including a sibling column's tag" do
      fab!(:sibling_tag) { Fabricate(:tag, name: "a-sibling") }
      fab!(:first_eligible_tag) { Fabricate(:tag, name: "b-eligible") }
      fab!(:last_eligible_tag) { Fabricate(:tag, name: "c-eligible") }
      fab!(:sibling_column) { Fabricate(:boards_column, board:, tag: sibling_tag) }

      let(:tags_needed) { [last_eligible_tag.name, sibling_tag.name, first_eligible_tag.name] }

      it "selects the alphabetically first eligible tag that will survive the move" do
        expect(fix).to eq("tag_ids" => [first_eligible_tag.id])
      end
    end

    context "when the alphabetically first repair tag requires a sibling column's tag" do
      fab!(:sibling_tag, :tag)
      fab!(:dependent_tag) { Fabricate(:tag, name: "a-dependent") }
      fab!(:eligible_tag) { Fabricate(:tag, name: "b-eligible") }
      fab!(:tag_group) do
        Fabricate(:tag_group, parent_tag_id: sibling_tag.id, tags: [dependent_tag])
      end
      fab!(:sibling_column) { Fabricate(:boards_column, board:, tag: sibling_tag) }
      fab!(:topic) { Fabricate(:topic, tags: [sibling_tag]) }

      let(:tags_needed) { [dependent_tag.name, eligible_tag.name] }

      it "selects the tag compatible with the untagged destination" do
        expect(fix).to eq("tag_ids" => [eligible_tag.id])
      end
    end

    context "when the alphabetically first repair tag's parent conflicts with an existing tag" do
      fab!(:existing_tag, :tag)
      fab!(:parent_tag, :tag)
      fab!(:dependent_tag) { Fabricate(:tag, name: "a-dependent") }
      fab!(:eligible_tag) { Fabricate(:tag, name: "b-eligible") }
      fab!(:exclusive_group) do
        Fabricate(:tag_group, tags: [existing_tag, parent_tag], one_per_topic: true)
      end
      fab!(:dependent_group) do
        Fabricate(:tag_group, parent_tag_id: parent_tag.id, tags: [dependent_tag])
      end
      fab!(:topic) { Fabricate(:topic, tags: [existing_tag]) }

      let(:tags_needed) { [dependent_tag.name, eligible_tag.name] }

      it "selects the tag that can be added alongside the topic's existing tag" do
        expect(fix).to eq("tag_ids" => [eligible_tag.id])
      end
    end

    context "when the first visible repair tag conflicts with a retained tag for an administrator" do
      fab!(:acting_user, :admin)
      fab!(:existing_tag, :tag)
      fab!(:conflicting_tag) { Fabricate(:tag, name: "a-conflicting") }
      fab!(:eligible_tag) { Fabricate(:tag, name: "b-eligible") }
      fab!(:exclusive_group) do
        Fabricate(:tag_group, tags: [existing_tag, conflicting_tag], one_per_topic: true)
      end
      fab!(:topic) { Fabricate(:topic, tags: [existing_tag]) }

      let(:tags_needed) { [conflicting_tag.name, eligible_tag.name] }

      before do
        SiteSetting.tagging_enabled = true
        board.update!(tag_ids: [conflicting_tag.id, eligible_tag.id])
      end

      it "chooses the compatible repair tag" do
        expect(fix).to eq("tag_ids" => [eligible_tag.id])
      end
    end

    context "when the target category restricts the available tags" do
      fab!(:allowed_tag) { Fabricate(:tag, name: "b-allowed") }
      fab!(:other_tag) { Fabricate(:tag, name: "a-other") }
      fab!(:target_category) { Fabricate(:category, allowed_tags: [allowed_tag.name]) }

      let(:tags_needed) { [other_tag.name, allowed_tag.name] }

      before { column.update!(move_to_category: target_category) }

      it "selects a tag permitted in the destination's configured category" do
        expect(fix).to eq("tag_ids" => [allowed_tag.id])
      end
    end

    context "when a category needs more tags than the repair provides" do
      fab!(:acting_user, :trust_level_2)
      fab!(:required_tag, :tag)
      fab!(:first_category) { Fabricate(:category, minimum_required_tags: 2) }
      fab!(:second_category, :category)

      let(:categories_needed) { [first_category.id, second_category.id] }
      let(:tags_needed) { [required_tag.name] }

      before { SiteSetting.tagging_enabled = true }

      it "chooses the first category whose minimum is met by the repair tag" do
        expect(fix).to eq("category_id" => second_category.id, "tag_ids" => [required_tag.id])
      end
    end
  end
end
