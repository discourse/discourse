# encoding: UTF-8
# frozen_string_literal: true

require "discourse_tagging"

# More tests are found in the category_tag_spec integration specs

RSpec.describe DiscourseTagging do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  let(:admin_guardian) { Guardian.new(admin) }
  let(:moderator_guardian) { Guardian.new(moderator) }
  let(:guardian) { Guardian.new(user) }

  fab!(:tag1) { Fabricate(:tag, name: "fun") }
  fab!(:tag2) { Fabricate(:tag, name: "fun2") }
  fab!(:tag3) { Fabricate(:tag, name: "Fun3") }

  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
  end

  describe "visible_tags" do
    fab!(:tag4) { Fabricate(:tag, name: "fun4") }

    fab!(:user2, :user)
    let(:guardian2) { Guardian.new(user2) }

    fab!(:group) { Fabricate(:group, name: "my-group") }
    fab!(:group_user) { Fabricate(:group_user, group: group, user: user) }

    fab!(:tag_group2) do
      Fabricate(:tag_group, permissions: { "everyone" => 1 }, tag_names: [tag2.name])
    end

    fab!(:tag_group3) do
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [tag3.name])
    end

    fab!(:tag_group4) do
      Fabricate(:tag_group, permissions: { "my-group" => 1 }, tag_names: [tag4.name])
    end

    context "for admin" do
      it "includes tags with no tag_groups" do
        expect(DiscourseTagging.visible_tags(admin_guardian)).to include(tag1)
      end

      it "includes tags with tags visible to everyone" do
        expect(DiscourseTagging.visible_tags(admin_guardian)).to include(tag2)
      end

      it "includes tags which are visible to staff" do
        expect(DiscourseTagging.visible_tags(admin_guardian)).to include(tag3)
      end

      it "includes tags which are visible to members of certain groups" do
        expect(DiscourseTagging.visible_tags(admin_guardian)).to include(tag4)
      end
    end

    context "for users in a group" do
      it "includes tags with no tag_groups" do
        expect(DiscourseTagging.visible_tags(guardian)).to include(tag1)
      end

      it "includes tags with tags visible to everyone" do
        expect(DiscourseTagging.visible_tags(guardian)).to include(tag2)
      end

      it "does not include tags which are only visible to staff" do
        expect(DiscourseTagging.visible_tags(guardian)).not_to include(tag3)
      end

      it "includes tags which are visible to members of the group" do
        expect(DiscourseTagging.visible_tags(guardian)).to include(tag4)
      end
    end

    context "for other users" do
      it "includes tags with no tag_groups" do
        expect(DiscourseTagging.visible_tags(guardian2)).to include(tag1)
      end

      it "includes tags with tags visible to everyone" do
        expect(DiscourseTagging.visible_tags(guardian2)).to include(tag2)
      end

      it "does not include tags which are only visible to staff" do
        expect(DiscourseTagging.visible_tags(guardian2)).not_to include(tag3)
      end

      it "does not include tags which are visible to members of another group" do
        expect(DiscourseTagging.visible_tags(guardian2)).not_to include(tag4)
      end
    end

    context "for moderator with admin-only tags" do
      fab!(:admin_only_tag, :tag)
      let!(:admin_tag_group) do
        Fabricate(:tag_group, permissions: { "admins" => 1 }, tag_names: [admin_only_tag.name])
      end

      it "does not include admin-only tags for moderators" do
        expect(DiscourseTagging.visible_tags(moderator_guardian)).not_to include(admin_only_tag)
      end

      it "includes staff-visible tags for moderators" do
        expect(DiscourseTagging.visible_tags(moderator_guardian)).to include(tag3)
      end

      it "includes admin-only tags for admins" do
        expect(DiscourseTagging.visible_tags(admin_guardian)).to include(admin_only_tag)
      end
    end
  end

  describe ".filter_visible_in_accessible_categories" do
    it "treats a nil guardian as anonymous" do
      public_tag = Fabricate(:tag)
      restricted_tag = Fabricate(:tag)
      private_category = Fabricate(:private_category, group: Group[:staff])
      private_category.tags = [restricted_tag]

      visible_tags =
        DiscourseTagging.filter_visible_in_accessible_categories(
          Tag.where(id: [public_tag.id, restricted_tag.id]),
        )

      expect(visible_tags).to contain_exactly(public_tag)
    end
  end

  describe "#validate_one_tag_from_group_per_topic" do
    fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2, tag3], one_per_topic: true) }
    fab!(:topic)
    fab!(:category) { Fabricate(:category, allowed_tag_groups: [tag_group.name]) }

    it "returns true if the topic doesn't belong to a category" do
      result =
        DiscourseTagging.validate_one_tag_from_group_per_topic(guardian, topic, nil, [tag1, tag2])
      expect(result).to eq(true)
    end

    it "returns true if only one tag is provided" do
      result =
        DiscourseTagging.validate_one_tag_from_group_per_topic(guardian, topic, category, [tag1])
      expect(result).to eq(true)

      result =
        DiscourseTagging.validate_one_tag_from_group_per_topic(guardian, topic, category, [tag2])
      expect(result).to eq(true)
    end

    it "returns true if only one tag in the group matches" do
      tag4 = Fabricate(:tag, name: "fun4")

      result =
        DiscourseTagging.validate_one_tag_from_group_per_topic(
          guardian,
          topic,
          category,
          [tag1, tag4],
        )
      expect(result).to eq(true)
    end

    context "when it fails" do
      it "returns false if more than one tag from the group is provided" do
        result =
          DiscourseTagging.validate_one_tag_from_group_per_topic(
            guardian,
            topic,
            category,
            [tag1, tag2],
          )

        expect(topic.errors[:base]&.first).to eq(
          I18n.t(
            "tags.limited_to_one_tag_from_group",
            tags: [tag1.name, tag2.name].sort.join(", "),
          ),
        )
        expect(result).to eq(false)
      end

      it "returns multiple errors when incompatible sets from more then one group are detected" do
        tag4 = Fabricate(:tag, name: "fun4")
        tag5 = Fabricate(:tag, name: "fun5")
        tag_group2 = Fabricate(:tag_group, tags: [tag4, tag5], one_per_topic: true)
        category2 = Fabricate(:category, allowed_tag_groups: [tag_group.name, tag_group2.name])

        result =
          DiscourseTagging.validate_one_tag_from_group_per_topic(
            guardian,
            topic,
            category2,
            [tag1, tag2, tag4, tag5],
          )

        expect(topic.errors[:base]).to contain_exactly(
          *[[tag1.name, tag2.name], [tag4.name, tag5.name]].map do |failed_set|
            I18n.t("tags.limited_to_one_tag_from_group", tags: failed_set.sort.join(", "))
          end,
        )
        expect(result).to eq(false)
      end
    end
  end

  describe "#filter_tags_violating_one_tag_from_group_per_topic" do
    fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2, tag3], one_per_topic: true) }

    context "when the topic doesn't belong to a category" do
      it "does not return tags that are not violating the one tag from group per topic rule" do
        tag4 = Fabricate(:tag, name: "fun4")
        tag5 = Fabricate(:tag, name: "fun5")

        invalid_tags =
          DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
            guardian,
            nil,
            [tag4, tag5],
          )
        expect(invalid_tags).to be_empty
      end

      it "returns tags that are violating the one tag from group per topic rule when there is only one group" do
        invalid_tags =
          DiscourseTagging
            .filter_tags_violating_one_tag_from_group_per_topic(guardian, nil, [tag1, tag2])
            .values
            .first
            .map(&:name)
        expect(invalid_tags).to contain_exactly(tag1.name, tag2.name)
      end
    end

    context "when the topic belongs to a category" do
      context "when the category only allows tags from some tag groups" do
        it "returns tags that are violating the one tag from group per topic rule when there is only one group" do
          category = Fabricate(:category, allowed_tag_groups: [tag_group.name])

          [[tag1, tag2], [tag1, tag3], [tag2, tag3], [tag1, tag2, tag3]].each do |test_values|
            invalid_tags =
              DiscourseTagging
                .filter_tags_violating_one_tag_from_group_per_topic(guardian, category, test_values)
                .values
                .first
                .map(&:name)
            expect(invalid_tags).to contain_exactly(*test_values.map(&:name))
          end
        end

        it "returns tags that are violating the one tag from group per topic rule when there are multiple groups" do
          tag4 = Fabricate(:tag, name: "fun4")
          tag5 = Fabricate(:tag, name: "fun5")

          tag_group2 = Fabricate(:tag_group, tags: [tag4, tag5], one_per_topic: true)

          category = Fabricate(:category, allowed_tag_groups: [tag_group.name, tag_group2.name])

          [
            [tag1, tag2],
            [tag1, tag3],
            [tag2, tag3],
            [tag1, tag2, tag3],
            [tag4, tag5],
          ].each do |test_values|
            invalid_tags =
              DiscourseTagging
                .filter_tags_violating_one_tag_from_group_per_topic(guardian, category, test_values)
                .values
                .first
                .map(&:name)
            expect(invalid_tags).to contain_exactly(*test_values.map(&:name))
          end

          invalid_tags =
            DiscourseTagging
              .filter_tags_violating_one_tag_from_group_per_topic(
                guardian,
                category,
                [tag1, tag2, tag4, tag5],
              )
              .values
              .map { |tags| tags.map(&:name) }
          expect(invalid_tags).to contain_exactly([tag1.name, tag2.name], [tag4.name, tag5.name])
        end

        it "returns an empty array when only one tag is provided" do
          tag4 = Fabricate(:tag, name: "fun4")
          tag5 = Fabricate(:tag, name: "fun5")

          tag_group2 = Fabricate(:tag_group, tags: [tag4, tag5], one_per_topic: true)

          category = Fabricate(:category, allowed_tag_groups: [tag_group.name, tag_group2.name])

          [tag1, tag2, tag3, tag4, tag5].each do |tag|
            invalid_tags =
              DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
                guardian,
                category,
                [tag],
              )
            expect(invalid_tags).to be_empty
          end
        end

        it "returns and empty array if the tags don't belong to a tag group" do
          tag4 = Fabricate(:tag, name: "fun4")
          tag5 = Fabricate(:tag, name: "fun5")

          category = Fabricate(:category, allowed_tag_groups: [tag_group.name])

          invalid_tags =
            DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
              guardian,
              category,
              [tag4, tag5],
            )
          expect(invalid_tags).to be_empty
        end
      end

      context "when some tag groups are required in the category" do
        it "returns tags that are violating the one tag from group per topic rule when there is only one group" do
          category =
            Fabricate(
              :category,
              category_required_tag_groups: [
                CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
              ],
            )

          [[tag1, tag2], [tag1, tag3], [tag2, tag3], [tag1, tag2, tag3]].each do |test_values|
            invalid_tags =
              DiscourseTagging
                .filter_tags_violating_one_tag_from_group_per_topic(guardian, category, test_values)
                .values
                .first
                .map(&:name)
            expect(invalid_tags).to contain_exactly(*test_values.map(&:name))
          end
        end

        it "returns tags that are violating the one tag from group per topic rule when there are multiple groups" do
          tag4 = Fabricate(:tag, name: "fun4")
          tag5 = Fabricate(:tag, name: "fun5")

          tag_group2 = Fabricate(:tag_group, tags: [tag4, tag5], one_per_topic: true)

          category =
            Fabricate(
              :category,
              category_required_tag_groups: [
                CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
                CategoryRequiredTagGroup.new(tag_group: tag_group2, min_count: 1),
              ],
            )

          [
            [tag1, tag2],
            [tag1, tag3],
            [tag2, tag3],
            [tag1, tag2, tag3],
            [tag4, tag5],
          ].each do |test_values|
            invalid_tags =
              DiscourseTagging
                .filter_tags_violating_one_tag_from_group_per_topic(guardian, category, test_values)
                .values
                .first
                .map(&:name)
            expect(invalid_tags).to contain_exactly(*test_values.map(&:name))
          end

          invalid_tags =
            DiscourseTagging
              .filter_tags_violating_one_tag_from_group_per_topic(
                guardian,
                category,
                [tag1, tag2, tag4, tag5],
              )
              .values
              .map { |tags| tags.map(&:name) }
          expect(invalid_tags).to contain_exactly([tag1.name, tag2.name], [tag4.name, tag5.name])
        end

        it "returns an empty array when only one tag is provided" do
          tag4 = Fabricate(:tag, name: "fun4")
          tag5 = Fabricate(:tag, name: "fun5")

          tag_group2 = Fabricate(:tag_group, tags: [tag4, tag5], one_per_topic: true)

          category =
            Fabricate(
              :category,
              category_required_tag_groups: [
                CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
                CategoryRequiredTagGroup.new(tag_group: tag_group2, min_count: 1),
              ],
            )

          [tag1, tag2, tag3, tag4, tag5].each do |tag|
            invalid_tags =
              DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
                guardian,
                category,
                [tag],
              )
            expect(invalid_tags).to be_empty
          end
        end

        it "returns and empty array if the tags don't belong to a tag group" do
          tag4 = Fabricate(:tag, name: "fun4")
          tag5 = Fabricate(:tag, name: "fun5")

          category =
            Fabricate(
              :category,
              category_required_tag_groups: [
                CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
              ],
            )

          invalid_tags =
            DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
              guardian,
              category,
              [tag4, tag5],
            )
          expect(invalid_tags).to be_empty
        end
      end
    end
  end

  describe "filter_allowed_tags" do
    context "when ordering by recent tag ids" do
      fab!(:popular_tag) { Fabricate(:tag, name: "popular", public_topic_count: 100) }
      fab!(:recent_tag) { Fabricate(:tag, name: "recent", public_topic_count: 1) }

      it "lists the given tag ids first, then falls back to popularity" do
        names =
          DiscourseTagging.filter_allowed_tags(
            guardian,
            for_input: true,
            order_recent_tag_ids: [recent_tag.id],
          ).map(&:name)

        expect(names.first).to eq("recent")
        expect(names).to include("popular")
        expect(names.index("recent")).to be < names.index("popular")
      end

      it "orders multiple recent tag ids by their position in the list" do
        names =
          DiscourseTagging.filter_allowed_tags(
            guardian,
            for_input: true,
            order_popularity: true,
            order_recent_tag_ids: [tag2.id, tag1.id],
          ).map(&:name)

        expect(names.first(2)).to eq([tag2.name, tag1.name])
      end

      it "produces the same result as popularity ordering when no recent tag ids are given" do
        with_empty =
          DiscourseTagging.filter_allowed_tags(
            guardian,
            for_input: true,
            order_popularity: true,
            order_recent_tag_ids: [],
          ).map(&:name)
        without =
          DiscourseTagging.filter_allowed_tags(
            guardian,
            for_input: true,
            order_popularity: true,
          ).map(&:name)

        expect(with_empty).to eq(without)
      end

      it "orders by staff_topic_count for staff without raising" do
        names =
          DiscourseTagging.filter_allowed_tags(
            admin_guardian,
            for_input: true,
            order_popularity: true,
            order_recent_tag_ids: [recent_tag.id],
          ).map(&:name)

        expect(names.first).to eq("recent")
      end

      it "does not surface a recent tag id the user is not allowed to see" do
        secret_tag = Fabricate(:tag, name: "secret")
        Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [secret_tag.name])

        names =
          DiscourseTagging.filter_allowed_tags(
            guardian,
            for_input: true,
            order_popularity: true,
            order_recent_tag_ids: [secret_tag.id],
          ).map(&:name)

        expect(names).not_to include("secret")
      end
    end

    context "for input fields" do
      it "doesn't return selected tags if there's a search term" do
        tags =
          DiscourseTagging.filter_allowed_tags(
            Guardian.new(user),
            selected_tags: [tag2.name],
            for_input: true,
            term: "fun",
          ).map(&:name)
        expect(tags).to contain_exactly(tag1.name, tag3.name)
      end

      it "doesn't return selected tags if there's no search term" do
        tags =
          DiscourseTagging.filter_allowed_tags(
            Guardian.new(user),
            selected_tags: [tag2.name],
            for_input: true,
          ).map(&:name)
        expect(tags).to contain_exactly(tag1.name, tag3.name)
      end

      context "with tags with underscores" do
        fab!(:tag_with_underscore) { Fabricate(:tag, name: "tag_1") }
        fab!(:another_tag_with_underscore) do
          Fabricate(:tag, name: "tag_1a", public_topic_count: 10)
        end

        it "puts the exact match at the start of the results" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              nil,
              term: "tag_1",
              order_search_results: true,
            ).map(&:name)

          expect(tags).to eq(%w[tag_1 tag_1a])
        end
      end

      context "with tag with colon" do
        fab!(:tag_with_colon) { Fabricate(:tag, name: "with:colon") }

        it "can use it as selected tag" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              selected_tags: [tag_with_colon.name],
              for_input: true,
            ).map(&:name)
          expect(tags).to contain_exactly(tag1.name, tag2.name, tag3.name)
        end

        it "can search for tags with colons" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              term: "with:c",
              order_search_results: true,
            ).map(&:name)
          expect(tags).to contain_exactly(tag_with_colon.name)
        end

        it "can limit results to the tag" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_topic: true,
              only_tag_names: [tag_with_colon.name],
            ).map(&:name)
          expect(tags).to contain_exactly(tag_with_colon.name)
        end
      end

      context "with tags visible only to staff" do
        fab!(:hidden_tag, :tag)
        let!(:staff_tag_group) do
          Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
        end

        it "returns staff tags to admins" do
          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(admin)).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, hidden_tag]))
        end

        it "returns staff tags to moderators" do
          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(moderator), for_input: true).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, hidden_tag]))
        end

        it "hides staff tags from non-staff users" do
          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(user)).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))
        end
      end

      context "with tags visible only to admins" do
        fab!(:admin_only_tag, :tag)
        let!(:admin_tag_group) do
          Fabricate(:tag_group, permissions: { "admins" => 1 }, tag_names: [admin_only_tag.name])
        end

        it "returns admin-only tags to admins" do
          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(admin), for_input: true).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, admin_only_tag]))
        end

        it "hides admin-only tags from moderators" do
          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(moderator), for_input: true).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))
        end

        it "hides admin-only tags from regular users" do
          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(user), for_input: true).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))
        end
      end

      context "with tags visible only to non-admin group" do
        fab!(:hidden_tag, :tag)
        fab!(:group) { Fabricate(:group, name: "my-group") }
        let!(:user_tag_group) do
          Fabricate(:tag_group, permissions: { "my-group" => 1 }, tag_names: [hidden_tag.name])
        end

        before { group.add(user) }

        it "returns all tags to group members" do
          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(user)).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, hidden_tag]))
        end

        it "allows a tag group to have multiple group permissions" do
          group2 = Fabricate(:group, name: "another-group")
          user2 = Fabricate(:user)
          user3 = Fabricate(:user)
          group2.add(user2)
          user_tag_group.update!(permissions: { "my-group" => 1, "another-group" => 1 })

          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(user)).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, hidden_tag]))

          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(user2)).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, hidden_tag]))

          tags = DiscourseTagging.filter_allowed_tags(Guardian.new(user3)).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))
        end

        it "shows group tags to group members" do
          tags = DiscourseTagging.hidden_tag_names(Guardian.new(user)).to_a
          expect(sorted_tag_names(tags)).to eq([])
        end

        it "hides group tags from non-members" do
          other_user = Fabricate(:user)
          tags = DiscourseTagging.hidden_tag_names(Guardian.new(other_user)).to_a
          expect(sorted_tag_names(tags)).to eq([hidden_tag.name])
        end
      end

      context "with required tags from tag group" do
        fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2]) }
        fab!(:category) do
          Fabricate(
            :category,
            category_required_tag_groups: [
              CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
            ],
          )
        end

        it "returns the required tags if none have been selected" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              term: "fun",
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2]))
        end

        it "returns all allowed tags if a required tag is selected" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name],
              term: "fun",
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag2, tag3]))
        end

        it "returns required tags if not enough are selected" do
          category.category_required_tag_groups.first.update!(min_count: 2)
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name],
              term: "fun",
            ).to_a
          expect(sorted_tag_names(tags)).to contain_exactly(tag2.name)
        end

        it "lets staff ignore the requirement" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(admin),
              for_input: true,
              category: category,
              limit: 5,
            ).to_a

          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))
        end

        it "handles multiple required tag groups in sequence" do
          tag4 = Fabricate(:tag)
          tag_group_2 = Fabricate(:tag_group, tags: [tag4])
          CategoryRequiredTagGroup.create!(
            category: category,
            tag_group: tag_group_2,
            min_count: 1,
            order: 2,
          )

          category.reload

          # In the beginning, show tags for tag_group
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2]))

          # Once a tag_group tag has been selected, move on to tag_group_2 tags
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name],
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag4]))

          # Once all requirements are satisfied, show all tags
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name, tag4.name],
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag2, tag3]))
        end
      end

      context "with tag groups restricted to the category in which the number of tags per topic is limited to one" do
        fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2, tag3], one_per_topic: true) }
        fab!(:tag_group2) { Fabricate(:tag_group, tags: [tag1, tag2], one_per_topic: true) }

        it "doesn't return tags leaked from other tag groups containing the same tags" do
          # this tests covers the bug described in
          # https://meta.discourse.org/t/limiting-tags-to-categories-not-working-as-expected/263143

          category = Fabricate(:category, tag_groups: [tag_group])

          # In the beginning, show tags for tag_group
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))

          # Once a tag has been selected it should not return any tags from the same group
          # this is where the problem reported in the bug linked above was happening
          # If the user selected a tag that belonged only to the tag group restricted to the category but other tags
          # from the same tag group were also present in other tag groups, they were being returned because they were
          # bleeding from the tag list as the filter performed in the query was scoping only the category to apply the
          # restriction. Since the join was done on tag_id, it was returning all tags with the same ids even if they
          # actually belonged to other tag groups that should not be returned because the category was not restricted
          # to them
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag3.name],
            ).to_a
          expect(sorted_tag_names(tags)).to be_empty
        end

        it "doesn't return a tag excluded from a tag group even if also belongs to another allowed one" do
          tag4 = Fabricate(:tag)
          tag5 = Fabricate(:tag)
          tag_group3 = Fabricate(:tag_group, tags: [tag3, tag4], one_per_topic: true)

          category = Fabricate(:category, tag_groups: [tag_group, tag_group2, tag_group3])

          # In the beginning, show all expected tags
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, tag4]))

          # tag3 belongs to tag_group1 and tag_group3. no tags from both groups should be returned
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag3.name],
            ).to_a
          expect(sorted_tag_names(tags)).to be_empty

          # tag4 only belong belongs to tag_group3. tag1 and tag2 should be returned because they belong to tag_group1
          # and tag_group2 but don't belong to tag_group3
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag4.name],
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2]))
        end

        it "returns correctly tags from other restricted tag groups when they're not limited to one" do
          tag4 = Fabricate(:tag, name: "fun4")
          tag5 = Fabricate(:tag, name: "fun5")
          tag_group3 = Fabricate(:tag_group, tags: [tag4, tag5])

          category = Fabricate(:category, tag_groups: [tag_group, tag_group2, tag_group3])

          # In the beginning, show all expected tags
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3, tag4, tag5]))

          # Once a tag from a limited group has been selected it should not return any tags from the same group
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name],
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag4, tag5]))

          # if a tag from the group not limited to one tag is also selected the other should be returned
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name, tag4.name],
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag5]))

          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name, tag5.name],
            ).to_a
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag4]))

          # finally if all the tags from the group not limited to one tag are also selected, then there is no other
          # tag to return
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: [tag1.name, tag4.name, tag5.name],
            ).to_a
          expect(sorted_tag_names(tags)).to be_empty
        end
      end

      context "with many required tags in a tag group" do
        fab!(:tag4) { Fabricate(:tag, name: "T4") }
        fab!(:tag5) { Fabricate(:tag, name: "T5") }
        fab!(:tag6) { Fabricate(:tag, name: "T6") }
        fab!(:tag7) { Fabricate(:tag, name: "T7") }
        fab!(:tag_group) { Fabricate(:tag_group, tags: [tag1, tag2, tag4, tag5, tag6, tag7]) }
        fab!(:category) do
          Fabricate(
            :category,
            category_required_tag_groups: [
              CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
            ],
          )
        end

        it "returns required tags for staff by default" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(admin),
              for_input: true,
              category: category,
            ).to_a
          expect(sorted_tag_names(tags)).to eq(
            sorted_tag_names([tag1, tag2, tag4, tag5, tag6, tag7]),
          )
        end

        it "ignores required tags for staff when searching using a term" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(admin),
              for_input: true,
              category: category,
              term: "fun",
            ).to_a

          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))
        end

        it "returns required tags for nonstaff and overrides limit" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              limit: 5,
              category: category,
            ).to_a
          expect(sorted_tag_names(tags)).to eq(
            sorted_tag_names([tag1, tag2, tag4, tag5, tag6, tag7]),
          )
        end
      end

      context "with empty term" do
        it "works with an empty term" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              term: "",
              order_search_results: true,
            ).map(&:name)
          expect(sorted_tag_names(tags)).to eq(sorted_tag_names([tag1, tag2, tag3]))
        end
      end

      context "with tag synonyms" do
        fab!(:base_tag) { Fabricate(:tag, name: "discourse") }
        fab!(:synonym) { Fabricate(:tag, name: "discource", target_tag: base_tag) }

        it "returns synonyms by default" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              term: "disc",
            ).map(&:name)
          expect(tags).to contain_exactly(base_tag.name, synonym.name)
        end

        it "excludes synonyms with exclude_synonyms param" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              exclude_synonyms: true,
              term: "disc",
            ).map(&:name)
          expect(tags).to contain_exactly(base_tag.name)
        end

        it "excludes tags with synonyms with exclude_has_synonyms params" do
          tags =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              exclude_has_synonyms: true,
              term: "disc",
            ).map(&:name)
          expect(tags).to contain_exactly(synonym.name)
        end

        it "can exclude synonyms and tags with synonyms" do
          expect(
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              exclude_has_synonyms: true,
              exclude_synonyms: true,
              term: "disc",
            ),
          ).to be_empty
        end
      end

      context "with tags in multiple groups" do
        fab!(:shared_tag1) { Fabricate(:tag, name: "shared1") }
        fab!(:shared_tag2) { Fabricate(:tag, name: "shared2") }
        fab!(:unrestricted_tag_group) { Fabricate(:tag_group, tags: [shared_tag1, shared_tag2]) }
        fab!(:category_tag_group) { Fabricate(:tag_group, tags: [shared_tag1, shared_tag2]) }
        fab!(:category) { Fabricate(:category, allowed_tag_groups: [category_tag_group.name]) }

        it "correctly respects enabled one_per_topic option from tag_group that is restricted to a category" do
          category_tag_group.update!(one_per_topic: true)
          unrestricted_tag_group.update!(one_per_topic: false)

          allowed =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
            )

          expect(allowed.map(&:name)).to contain_exactly("shared1", "shared2")

          allowed_after_selection =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: ["shared1"],
            )

          expect(allowed_after_selection.map(&:name)).to be_empty
        end

        it "does not apply enabled one_per_topic option from other tag groups when category restricts to a tag group that disables one_per_topic option" do
          category_tag_group.update!(one_per_topic: false)
          unrestricted_tag_group.update!(one_per_topic: true)

          allowed =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
            )

          expect(allowed.map(&:name)).to contain_exactly("shared1", "shared2")

          allowed_after_selection =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: ["shared1"],
            )

          expect(allowed_after_selection.map(&:name)).to contain_exactly("shared2")
        end
      end

      context "with allow_global_tags and one_per_topic on global tag group" do
        fab!(:global_tag1) { Fabricate(:tag, name: "global1") }
        fab!(:global_tag2) { Fabricate(:tag, name: "global2") }
        fab!(:category_tag1) { Fabricate(:tag, name: "cat1") }
        fab!(:category_tag2) { Fabricate(:tag, name: "cat2") }
        fab!(:global_tag_group) do
          Fabricate(:tag_group, tags: [global_tag1, global_tag2], one_per_topic: true)
        end
        fab!(:category_tag_group) do
          Fabricate(:tag_group, tags: [category_tag1, category_tag2], one_per_topic: false)
        end
        fab!(:category) do
          Fabricate(
            :category,
            allowed_tag_groups: [category_tag_group.name],
            allow_global_tags: true,
          )
        end

        it "respects one_per_topic from global tag groups when allow_global_tags is true" do
          allowed =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
            )

          expect(allowed.map(&:name)).to include("global1", "global2", "cat1", "cat2")

          allowed_after_selection =
            DiscourseTagging.filter_allowed_tags(
              Guardian.new(user),
              for_input: true,
              category: category,
              selected_tags: ["global1"],
            )

          expect(allowed_after_selection.map(&:name)).to include("cat1", "cat2")
          expect(allowed_after_selection.map(&:name)).not_to include("global2")
        end
      end
    end
  end

  describe "filter_visible" do
    fab!(:hidden_tag, :tag)
    let!(:staff_tag_group) do
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
    end

    fab!(:topic) { Fabricate(:topic, tags: [tag1, tag2, tag3, hidden_tag]) }

    it "returns all tags to staff" do
      tags = DiscourseTagging.filter_visible(topic.tags, Guardian.new(admin))
      expect(tags.size).to eq(4)
      expect(tags).to contain_exactly(tag1, tag2, tag3, hidden_tag)
    end

    it "does not return hidden tags to non-staff" do
      tags = DiscourseTagging.filter_visible(topic.tags, Guardian.new(user))
      expect(tags.size).to eq(3)
      expect(tags).to contain_exactly(tag1, tag2, tag3)
    end

    it "returns staff only tags to everyone" do
      create_staff_only_tags(["important"])
      staff_tag = Tag.where(name: "important").first
      topic.tags << staff_tag
      tags = DiscourseTagging.filter_visible(topic.tags, Guardian.new(user))
      expect(tags.size).to eq(4)
      expect(tags).to contain_exactly(tag1, tag2, tag3, staff_tag)
    end
  end

  describe "without_pm_only_tags" do
    fab!(:pm_only_tag) { Fabricate(:tag, pm_topic_count: 1) }
    fab!(:used_tag) { Fabricate(:tag, public_topic_count: 1, staff_topic_count: 1) }
    fab!(:unused_tag, :tag)
    fab!(:staff_seen_tag) { Fabricate(:tag, staff_topic_count: 1, pm_topic_count: 1) }

    let(:all_tags) { Tag.where(id: [pm_only_tag, used_tag, unused_tag, staff_seen_tag]) }

    it "rejects tags only used in personal messages for users who cannot tag PMs" do
      tags = DiscourseTagging.without_pm_only_tags(all_tags, Guardian.new(user))
      expect(tags).to contain_exactly(used_tag, unused_tag)
    end

    it "uses the staff topic count for staff users" do
      tags = DiscourseTagging.without_pm_only_tags(all_tags, Guardian.new(admin))
      expect(tags).to contain_exactly(used_tag, unused_tag, staff_seen_tag)
    end

    it "keeps all tags for users who can tag PMs" do
      SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:trust_level_0]
      tags = DiscourseTagging.without_pm_only_tags(all_tags, Guardian.new(user))
      expect(tags).to contain_exactly(pm_only_tag, used_tag, unused_tag, staff_seen_tag)
    end
  end

  describe DiscourseTagging::TagSelection do
    it "resolves synonyms and defers creating new tags until the selection is applied" do
      topic = Fabricate(:topic)
      synonym = Fabricate(:tag, target_tag: tag1)
      Fabricate(:tag_group, tags: [tag1], parent_tag_id: tag2.id)
      selection = described_class.new(topic:, guardian:, tags: [synonym.name, "new-tag"])

      expect(selection).to be_valid
      expect(selection.resolved_tags.map(&:name)).to contain_exactly(
        tag1.name,
        tag2.name,
        "new-tag",
      )
      expect(Tag.where(name: "new-tag")).not_to exist

      expect { selection.apply }.to change(Tag, :count).by(1)
      expect(topic.reload.tags.map(&:name)).to contain_exactly(tag1.name, tag2.name, "new-tag")
    end

    it "resolves applicable parents without saving the selection" do
      global_parent = Fabricate(:tag)
      local_parent = Fabricate(:tag)
      Fabricate(:tag_group, tags: [tag1], parent_tag_id: global_parent.id)
      group = Fabricate(:tag_group, tags: [tag1], parent_tag_id: local_parent.id)
      category = Fabricate(:category, allowed_tag_groups: [group.name], allow_global_tags: false)
      topic = Fabricate(:topic, tags: [tag1])

      selection = described_class.new(topic:, guardian:, category:, tags: [tag1.name])
      expect(selection).to be_valid
      expect(selection).to be_changed
      expect(selection.resolved_tags).to contain_exactly(tag1, local_parent)
      expect(topic.reload.tags).to contain_exactly(tag1)

      category.update!(allow_global_tags: true)
      selection = described_class.new(topic:, guardian:, category:, tags: [tag1.name])
      expect(selection.missing_parent_tags).to contain_exactly(global_parent, local_parent)
      selection =
        described_class.new(topic:, guardian:, category:, tags: [tag1.name, local_parent.name])
      expect(selection.missing_parent_tags).to be_empty
    end
  end

  describe "tag_topic_by_names" do
    context "with a tag restricted to other categories" do
      fab!(:allowed_category, :category)
      fab!(:other_category, :category)
      fab!(:restricted_tag_group) { Fabricate(:tag_group, tag_names: ["events"]) }
      fab!(:topic_in_other_category) { Fabricate(:topic, category: other_category) }

      before do
        CategoryTagGroup.create!(category: allowed_category, tag_group: restricted_tag_group)
      end

      it "names the offending category instead of a generic error, even for admins" do
        valid =
          DiscourseTagging.tag_topic_by_names(
            topic_in_other_category,
            Guardian.new(admin),
            ["events"],
          )

        expect(valid).to eq(false)
        expect(topic_in_other_category.errors[:base]&.first).to eq(
          I18n.t(
            "tags.forbidden.tag_not_allowed_in_category",
            count: 1,
            tags: "events",
            category: other_category.name,
          ),
        )
      end
    end

    context "with visible but restricted tags" do
      fab!(:topic)

      before { create_staff_only_tags(["alpha"]) }

      it "regular users can't add staff-only tags" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), ["alpha"])
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t("tags.restricted_tag_disallowed", tag: "alpha"),
        )

        SiteSetting.force_lowercase_tags = false
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), ["ALPHA!"])
        expect(valid).to eq(false)
        expect(topic.reload.tags).to be_empty
      end

      it "does not send a discourse event for regular users who can't add staff-only tags" do
        events =
          DiscourseEvent.track_events do
            DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), ["alpha"])
          end
        expect(events.count).to eq(0)
      end

      it "staff can add staff-only tags" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), ["alpha"])
        expect(valid).to eq(true)
        expect(topic.errors[:base]).to be_empty
      end

      it "sends a discourse event when the staff adds a staff-only tag" do
        old_tag_names = topic.tags.pluck(:name)
        admin_guardian = Guardian.new(admin)
        tag_changed_event =
          DiscourseEvent
            .track_events { DiscourseTagging.tag_topic_by_names(topic, admin_guardian, ["alpha"]) }
            .last
        expect(tag_changed_event[:event_name]).to eq(:topic_tags_changed)
        expect(tag_changed_event[:params].first).to eq(topic)
        expect(tag_changed_event[:params].second[:old_tag_names]).to eq(old_tag_names)
        expect(tag_changed_event[:params].second[:new_tag_names]).to eq(["alpha"])
        expect(tag_changed_event[:params].second[:user]).to eq(admin_guardian.user)
      end

      context "with admin-only tags" do
        let(:tag_group) do
          Fabricate(
            :tag_group,
            name: "Admin Announcements",
            permissions: {
              "admins" => 1,
            },
            tag_names: ["announcements"],
          )
        end

        before { create_admin_only_tags(["announcements"]) }

        it "admins can use admin-only tags" do
          valid = DiscourseTagging.tag_topic_by_names(topic, admin_guardian, ["announcements"])
          expect(valid).to eq(true)
          expect(topic.errors[:base]).to be_empty
          expect(topic.tags.pluck(:name)).to contain_exactly("announcements")
        end

        it "moderators can't use admin-only tags" do
          valid = DiscourseTagging.tag_topic_by_names(topic, moderator_guardian, ["announcements"])
          expect(valid).to eq(false)
          expect(topic.errors[:base]&.first).to eq(
            I18n.t("tags.restricted_tag_disallowed", tag: "announcements"),
          )
        end
      end

      context "with non-staff users in tag group groups" do
        fab!(:non_staff_group) { Fabricate(:group, name: "non_staff_group") }

        before { create_limited_tags("Group for Non-Staff", non_staff_group.id, ["alpha"]) }

        it "can use hidden tag if in correct group" do
          non_staff_group.add(user)

          valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), ["alpha"])

          expect(valid).to eq(true)
          expect(topic.errors[:base]).to be_empty
        end

        it "returns an error if the user is not in the required group" do
          user2 = Fabricate(:user)
          valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user2), ["alpha"])
          expect(valid).to eq(false)
        end
      end
    end

    it "respects category allow_global_tags setting" do
      tag = Fabricate(:tag)
      other_tag = Fabricate(:tag)
      tag_group = Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [tag.name])
      category = Fabricate(:category, allowed_tag_groups: [tag_group.name])
      other_category = Fabricate(:category, allowed_tags: [other_tag.name])
      topic = Fabricate(:topic, category: category)

      result =
        DiscourseTagging.tag_topic_by_names(
          topic,
          Guardian.new(admin),
          [tag.name, other_tag.name, "hello"],
        )
      expect(result).to eq(true)
      expect(topic.tags.pluck(:name)).to contain_exactly(tag.name)

      category.update!(allow_global_tags: true)
      result =
        DiscourseTagging.tag_topic_by_names(
          topic,
          Guardian.new(admin),
          [tag.name, other_tag.name, "hello"],
        )
      expect(result).to eq(true)
      expect(topic.tags.pluck(:name)).to contain_exactly(tag.name, "hello")
    end

    it "raises an error if no tags could be updated" do
      tag = Fabricate(:tag)
      other_tag = Fabricate(:tag)
      tag_group = Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [tag.name])
      category = Fabricate(:category, allowed_tag_groups: [tag_group.name])
      other_category = Fabricate(:category, allowed_tags: [other_tag.name])
      topic = Fabricate(:topic, category: category)

      result = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [other_tag.name])
      expect(result).to eq(false)
      expect(topic.tags.pluck(:name)).to be_blank
    end

    it "can remove tags and keep existent ones" do
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      topic = Fabricate(:topic, tags: [tag1, tag2])
      Fabricate(:category, allowed_tags: [tag1.name])

      result = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [tag1.name])

      expect(result).to eq(true)
      expect(topic.reload.tags.pluck(:name)).to eq([tag1.name])
    end

    context "when respecting category minimum_required_tags setting" do
      fab!(:category) { Fabricate(:category, minimum_required_tags: 2) }
      fab!(:topic) { Fabricate(:topic, category: category) }

      it "when tags are not present" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [])
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t("tags.minimum_required_tags", count: category.minimum_required_tags),
        )
      end

      it "when tags are less than minimum_required_tags" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag1.name])
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t("tags.minimum_required_tags", count: category.minimum_required_tags),
        )
      end

      it "when tags are equal to minimum_required_tags" do
        valid =
          DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag1.name, tag2.name])
        expect(valid).to eq(true)
        expect(topic.errors[:base]).to be_empty
      end

      it "lets admin tag a topic regardless of minimum_required_tags" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [tag1.name])
        expect(valid).to eq(true)
        expect(topic.errors[:base]).to be_empty
      end
    end

    context "with hidden tags" do
      fab!(:hidden_tag, :tag)
      let!(:staff_tag_group) do
        Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      end

      fab!(:topic) { Fabricate(:topic, user: user) }
      fab!(:post) { Fabricate(:post, user: user, topic: topic, post_number: 1) }

      it "user cannot add hidden tag by knowing its name" do
        expect(
          PostRevisor.new(post).revise!(
            topic.user,
            raw: post.raw + " edit",
            tags: [hidden_tag.name],
          ),
        ).to be_falsey
        expect(topic.reload.tags).to be_empty
      end

      it "admin can add hidden tag" do
        expect(
          PostRevisor.new(post).revise!(admin, raw: post.raw, tags: [hidden_tag.name]),
        ).to be_truthy
        expect(topic.reload.tags).to eq([hidden_tag])
      end

      it "user does not get an error when editing their topic with a hidden tag" do
        PostRevisor.new(post).revise!(admin, raw: post.raw, tags: [hidden_tag.name])

        expect(
          PostRevisor.new(post).revise!(topic.user, raw: post.raw + " edit", tags: []),
        ).to be_truthy

        expect(topic.reload.tags).to eq([hidden_tag])
      end
    end

    context "with tag group with parent tag" do
      let(:topic) { Fabricate(:topic, user: user) }
      let(:post) { Fabricate(:post, user: user, topic: topic, post_number: 1) }
      let(:tag_group) { Fabricate(:tag_group, parent_tag_id: tag1.id) }

      before { tag_group.tags = [tag3] }

      it "can tag with parent" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag1.name])
        expect(valid).to eq(true)
        expect(topic.reload.tags.map(&:name)).to eq([tag1.name])
      end

      it "can tag with parent and a tag" do
        valid =
          DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag1.name, tag3.name])
        expect(valid).to eq(true)
        expect(topic.reload.tags.map(&:name)).to contain_exactly(*[tag1, tag3].map(&:name))
      end

      it "adds all parent tags that are missing" do
        parent_tag = Fabricate(:tag, name: "parent")
        tag_group2 = Fabricate(:tag_group, parent_tag_id: parent_tag.id)
        tag_group2.tags = [tag2]
        valid =
          DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag3.name, tag2.name])
        expect(valid).to eq(true)
        expect(topic.reload.tags.map(&:name)).to contain_exactly(
          *[tag1, tag2, tag3, parent_tag].map(&:name),
        )
      end

      it "fails when parent tag missing will conflict with another tag from tag group set to one tag per topic" do
        parent_tag = Fabricate(:tag, name: "parent-1")
        parent_tag2 = Fabricate(:tag, name: "parent-2")
        parent_tag_group =
          Fabricate(:tag_group, tags: [parent_tag, parent_tag2], one_per_topic: true)

        tag4 = Fabricate(:tag, name: "fun4")
        tag5 = Fabricate(:tag, name: "fun5")

        child_tag_group =
          Fabricate(:tag_group, tags: [tag1, tag2, tag3], parent_tag_id: parent_tag.id)
        child_tag_group2 = Fabricate(:tag_group, tags: [tag4, tag5], parent_tag_id: parent_tag2.id)

        tag_limited_category =
          Fabricate(
            :category,
            allowed_tag_groups: [
              parent_tag_group.name,
              child_tag_group.name,
              child_tag_group2.name,
            ],
          )

        topic = Fabricate(:topic, category: tag_limited_category)

        # tag2 will insert parent_tag which is missing. parent_tag will conflict with parent_tag2
        valid =
          DiscourseTagging.tag_topic_by_names(
            topic,
            Guardian.new(user),
            [parent_tag2.name, tag2.name],
          )
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t(
            "tags.limited_to_one_tag_from_group",
            tags: [parent_tag2.name, tag2.name].sort.join(", "),
          ),
        )

        topic = Fabricate(:topic, category: tag_limited_category)

        # tag4 will insert parent_tag2 which is missing. parent_tag will conflict with parent_tag2
        valid =
          DiscourseTagging.tag_topic_by_names(
            topic,
            Guardian.new(user),
            [parent_tag.name, tag1.name, tag4.name],
          )
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t(
            "tags.limited_to_one_tag_from_group",
            tags: [parent_tag.name, tag4.name].sort.join(", "),
          ),
        )
      end

      it "fails when multiple parent tag missing will conflict with another tag from tag group set to one tag per topic" do
        parent_tag = Fabricate(:tag, name: "parent-1")
        parent_tag2 = Fabricate(:tag, name: "parent-2")
        parent_tag3 = Fabricate(:tag, name: "parent-3")
        parent_tag_group =
          Fabricate(:tag_group, tags: [parent_tag, parent_tag2, parent_tag3], one_per_topic: true)

        tag4 = Fabricate(:tag, name: "fun4")
        tag5 = Fabricate(:tag, name: "fun5")

        child_tag_group =
          Fabricate(:tag_group, tags: [tag1, tag2, tag3], parent_tag_id: parent_tag.id)
        child_tag_group2 = Fabricate(:tag_group, tags: [tag4], parent_tag_id: parent_tag2.id)
        child_tag_group3 = Fabricate(:tag_group, tags: [tag5], parent_tag_id: parent_tag3.id)

        tag_limited_category =
          Fabricate(
            :category,
            allowed_tag_groups: [
              parent_tag_group.name,
              child_tag_group.name,
              child_tag_group2.name,
              child_tag_group3.name,
            ],
          )

        topic = Fabricate(:topic, category: tag_limited_category)

        # tag4 and tag5 will insert parent_tag2 and parent_tag3 which are missing. they will conflict with parent_tag
        valid =
          DiscourseTagging.tag_topic_by_names(
            topic,
            Guardian.new(user),
            [parent_tag.name, tag4.name, tag5.name],
          )
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t(
            "tags.limited_to_one_tag_from_group",
            tags: [parent_tag.name, tag4.name, tag5.name].sort.join(", "),
          ),
        )
      end

      it "fails when multiple parent tag missing will conflict in tag group set to one tag per topic" do
        parent_tag = Fabricate(:tag, name: "parent-1")
        parent_tag2 = Fabricate(:tag, name: "parent-2")
        parent_tag_group =
          Fabricate(:tag_group, tags: [parent_tag, parent_tag2], one_per_topic: true)

        tag4 = Fabricate(:tag, name: "fun4")
        tag5 = Fabricate(:tag, name: "fun5")

        child_tag_group =
          Fabricate(:tag_group, tags: [tag1, tag2, tag3], parent_tag_id: parent_tag.id)
        child_tag_group2 = Fabricate(:tag_group, tags: [tag4, tag5], parent_tag_id: parent_tag2.id)

        tag_limited_category =
          Fabricate(
            :category,
            allowed_tag_groups: [
              parent_tag_group.name,
              child_tag_group.name,
              child_tag_group2.name,
            ],
          )

        topic = Fabricate(:topic, category: tag_limited_category)

        # tag1 and tag4 will insert parent_tag and parent_tag2 which are missing. they will conflict with each other
        valid =
          DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag1.name, tag4.name])
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t(
            "tags.limited_to_one_tag_from_group",
            tags: [tag1.name, tag4.name].sort.join(", "),
          ),
        )
      end

      it "fails with multiple errors when parent tag missing will conflict in more than one tag group set to one tag per topic" do
        parent_tag = Fabricate(:tag, name: "parent-1")
        parent_tag2 = Fabricate(:tag, name: "parent-2")
        parent_tag_group =
          Fabricate(:tag_group, tags: [parent_tag, parent_tag2], one_per_topic: true)

        parent_tag3 = Fabricate(:tag, name: "parent-3")
        parent_tag4 = Fabricate(:tag, name: "parent-4")
        parent_tag_group2 =
          Fabricate(:tag_group, tags: [parent_tag3, parent_tag4], one_per_topic: true)

        tag4 = Fabricate(:tag, name: "fun4")

        child_tag_group = Fabricate(:tag_group, tags: [tag1], parent_tag_id: parent_tag.id)
        child_tag_group2 = Fabricate(:tag_group, tags: [tag2], parent_tag_id: parent_tag2.id)
        child_tag_group3 = Fabricate(:tag_group, tags: [tag3], parent_tag_id: parent_tag3.id)
        child_tag_group4 = Fabricate(:tag_group, tags: [tag4], parent_tag_id: parent_tag4.id)

        tag_limited_category =
          Fabricate(
            :category,
            allowed_tag_groups: [
              parent_tag_group.name,
              parent_tag_group2.name,
              child_tag_group.name,
              child_tag_group2.name,
              child_tag_group3.name,
              child_tag_group4.name,
            ],
          )

        topic = Fabricate(:topic, category: tag_limited_category)

        # tag2 will insert parent_tag2 which is missing. it will conflict with parent_tag
        # tag4 will insert parent_tag4 which is missing. it will conflict with parent_tag3
        valid =
          DiscourseTagging.tag_topic_by_names(
            topic,
            Guardian.new(user),
            [parent_tag.name, tag2.name, parent_tag3.name, tag4.name],
          )
        expect(valid).to eq(false)
        expect(topic.errors[:base]).to contain_exactly(
          *[[parent_tag.name, tag2.name], [parent_tag3.name, tag4.name]].map do |conflicting_tags|
            I18n.t("tags.limited_to_one_tag_from_group", tags: conflicting_tags.sort.join(", "))
          end,
        )
      end

      it "adds only the necessary parent tags" do
        common = Fabricate(:tag, name: "common")
        tag_group.tags = [tag3, common]

        parent_tag = Fabricate(:tag, name: "parent")
        tag_group2 = Fabricate(:tag_group, parent_tag_id: parent_tag.id)
        tag_group2.tags = [tag2, common]

        valid =
          DiscourseTagging.tag_topic_by_names(
            topic,
            Guardian.new(user),
            [parent_tag.name, common.name],
          )
        expect(valid).to eq(true)
        expect(topic.reload.tags.map(&:name)).to contain_exactly(*[parent_tag, common].map(&:name))
      end

      context "when a tag belongs to tag groups restricted to different categories" do
        fab!(:category_a_tag) { Fabricate(:tag, name: "cat-a-tag") }
        fab!(:parent_a) { Fabricate(:tag, name: "parent-a") }
        fab!(:parent_b) { Fabricate(:tag, name: "parent-b") }

        fab!(:tag_group_a) { Fabricate(:tag_group, parent_tag_id: parent_a.id, tags: [tag3]) }
        fab!(:tag_group_b) { Fabricate(:tag_group, parent_tag_id: parent_b.id, tags: [tag3]) }
        fab!(:category_a_tag_group) { Fabricate(:tag_group, tags: [category_a_tag]) }

        fab!(:category_a) do
          Fabricate(:category, allowed_tag_groups: [tag_group_a.name, category_a_tag_group.name])
        end
        fab!(:category_b) { Fabricate(:category, allowed_tag_groups: [tag_group_b.name]) }

        it "only adds parent tags from tag groups restricted to the topic's category" do
          topic_in_a = Fabricate(:topic, category: category_a)
          valid =
            DiscourseTagging.tag_topic_by_names(
              topic_in_a,
              Guardian.new(user),
              [category_a_tag.name, tag3.name],
            )
          expect(valid).to eq(true)
          tag_names = topic_in_a.reload.tags.map(&:name)
          expect(tag_names).to include(parent_a.name)
          expect(tag_names).not_to include(parent_b.name)
        end

        it "does not add parent tags from category-restricted groups when topic is in an unrestricted category" do
          unrestricted_category = Fabricate(:category)
          topic = Fabricate(:topic, category: unrestricted_category)
          valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag3.name])
          expect(valid).to eq(true)
          tag_names = topic.reload.tags.map(&:name)
          expect(tag_names).not_to include(parent_a.name)
          expect(tag_names).not_to include(parent_b.name)
        end

        context "with global tag groups" do
          fab!(:global_parent_tag) { Fabricate(:tag, name: "global-parent") }
          fab!(:global_only_tag) { Fabricate(:tag, name: "global-only-tag") }
          fab!(:global_tag_group) do
            Fabricate(:tag_group, parent_tag_id: global_parent_tag.id, tags: [global_only_tag])
          end

          context "when category allows global tags" do
            before { category_a.update!(allow_global_tags: true) }

            it "adds parent tags from global tag groups" do
              topic = Fabricate(:topic, category: category_a)
              valid =
                DiscourseTagging.tag_topic_by_names(
                  topic,
                  Guardian.new(user),
                  [category_a_tag.name, global_only_tag.name],
                )
              expect(valid).to eq(true)
              tag_names = topic.reload.tags.map(&:name)
              expect(tag_names).to include(global_parent_tag.name)
            end

            it "adds parent tags from both global and category-specific tag groups" do
              global_tag_group.tags = [global_only_tag, tag3]

              topic = Fabricate(:topic, category: category_a)
              valid =
                DiscourseTagging.tag_topic_by_names(
                  topic,
                  Guardian.new(user),
                  [category_a_tag.name, tag3.name, global_only_tag.name],
                )
              expect(valid).to eq(true)
              tag_names = topic.reload.tags.map(&:name)
              expect(tag_names).to include(parent_a.name)
              expect(tag_names).to include(global_parent_tag.name)
              expect(tag_names).not_to include(parent_b.name)
            end
          end

          context "when category does not allow global tags" do
            before { category_a.update!(allow_global_tags: false) }

            it "does not add parent tags from global tag groups" do
              category_a_tag_group.tags = [category_a_tag, global_only_tag]

              topic = Fabricate(:topic, category: category_a)
              valid =
                DiscourseTagging.tag_topic_by_names(
                  topic,
                  Guardian.new(user),
                  [category_a_tag.name, global_only_tag.name],
                )
              expect(valid).to eq(true)
              tag_names = topic.reload.tags.map(&:name)
              expect(tag_names).not_to include(global_parent_tag.name)
            end

            it "still adds parent tags from category-specific tag groups" do
              topic = Fabricate(:topic, category: category_a)
              valid =
                DiscourseTagging.tag_topic_by_names(
                  topic,
                  Guardian.new(user),
                  [category_a_tag.name, tag3.name],
                )
              expect(valid).to eq(true)
              tag_names = topic.reload.tags.map(&:name)
              expect(tag_names).to include(parent_a.name)
              expect(tag_names).not_to include(parent_b.name)
            end
          end
        end
      end
    end

    context "when enforcing required tags from a tag group" do
      fab!(:category)
      fab!(:tag_group)
      fab!(:topic) { Fabricate(:topic, category: category) }

      before do
        tag_group.tags = [tag1, tag2]
        category.update(
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
          ],
        )
      end

      it "when no tags are present" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [])
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t(
            "tags.required_tags_from_group",
            count: 1,
            tag_group_name: tag_group.name,
            tags: tag_group.tags.pluck(:name).join(", "),
          ),
        )
      end

      it "when tags are not part of the tag group" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag3.name])
        expect(valid).to eq(false)
        expect(topic.errors[:base]&.first).to eq(
          I18n.t(
            "tags.required_tags_from_group",
            count: 1,
            tag_group_name: tag_group.name,
            tags: tag_group.tags.pluck(:name).join(", "),
          ),
        )
      end

      it "when requirement is met" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag1.name])
        expect(valid).to eq(true)
        valid =
          DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag1.name, tag2.name])
        expect(valid).to eq(true)
        valid =
          DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [tag2.name, tag3.name])
        expect(valid).to eq(true)
      end

      it "lets staff ignore the restriction" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [])
        expect(valid).to eq(true)
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(admin), [tag3.name])
        expect(valid).to eq(true)
      end
    end

    context "with tag synonyms" do
      fab!(:topic)

      fab!(:syn1) { Fabricate(:tag, name: "synonym1", target_tag: tag1) }
      fab!(:syn2) { Fabricate(:tag, name: "synonym2", target_tag: tag1) }

      it "uses the base tag when a synonym is given" do
        valid = DiscourseTagging.tag_topic_by_names(topic, Guardian.new(user), [syn1.name])
        expect(valid).to eq(true)
        expect(topic.errors[:base]).to be_empty
        expect_same_tag_names(topic.reload.tags, [tag1])
      end

      it "handles multiple synonyms for the same tag" do
        valid =
          DiscourseTagging.tag_topic_by_names(
            topic,
            Guardian.new(user),
            [tag1.name, syn1.name, syn2.name],
          )
        expect(valid).to eq(true)
        expect(topic.errors[:base]).to be_empty
        expect_same_tag_names(topic.reload.tags, [tag1])
      end
    end
  end

  describe ".tag_topic" do
    fab!(:topic)
    fab!(:tag1) { Fabricate(:tag, name: "tag1") }
    fab!(:tag2) { Fabricate(:tag, name: "tag2") }

    it "allows tagging topics by an array of tag names" do
      valid = DiscourseTagging.tag_topic(topic, Guardian.new(admin), %w[tag1 tag2])
      expect(valid).to eq(true)
      expect(topic.reload.tags).to contain_exactly(tag1, tag2)
    end

    it "allows tagging topics by an array of hash with the id key" do
      valid =
        DiscourseTagging.tag_topic(
          topic,
          Guardian.new(admin),
          [{ id: tag1.id, name: "tHE wROnG nAme" }, { id: tag2.id, name: "tag2" }],
        )
      expect(valid).to eq(true)
      expect(topic.reload.tags).to contain_exactly(tag1, tag2)
    end

    it "allows tagging topics using new tags" do
      valid =
        DiscourseTagging.tag_topic(
          topic,
          Guardian.new(admin),
          [{ name: "new-tag-a" }, { name: "new-tag-b" }],
        )
      expect(valid).to eq(true)
      expect(topic.reload.tags.pluck(:name)).to contain_exactly("new-tag-a", "new-tag-b")
    end

    it "can tag topics using old and new tags" do
      valid =
        DiscourseTagging.tag_topic(
          topic,
          Guardian.new(admin),
          [{ id: tag1.id, name: "tag1" }, { name: "brand-new" }],
        )
      expect(valid).to eq(true)
      expect(topic.reload.tags.pluck(:name)).to contain_exactly("tag1", "brand-new")
    end

    it "clears tags when given blank input" do
      topic.tags = [tag1]
      topic.save!
      valid = DiscourseTagging.tag_topic(topic, Guardian.new(admin), [])
      expect(valid).to eq(true)
      expect(topic.reload.tags).to be_empty
    end
  end

  describe "tag_topic_by_ids" do
    fab!(:topic)
    fab!(:tag1) { Fabricate(:tag, name: "tag1") }
    fab!(:tag2) { Fabricate(:tag, name: "tag2") }

    it "tags a topic using tag IDs" do
      valid = DiscourseTagging.tag_topic_by_ids(topic, Guardian.new(admin), [tag1.id, tag2.id])
      expect(valid).to eq(true)
      expect(topic.reload.tags).to contain_exactly(tag1, tag2)
    end

    it "returns false for non-existent IDs" do
      valid = DiscourseTagging.tag_topic_by_ids(topic, Guardian.new(admin), [-1])
      expect(valid).to eq(true) # succeeds but with no tags
      expect(topic.reload.tags).to be_empty
    end

    it "clears tags when given empty array" do
      topic.tags = [tag1]
      topic.save!
      valid = DiscourseTagging.tag_topic_by_ids(topic, Guardian.new(admin), [])
      expect(valid).to eq(true)
      expect(topic.reload.tags).to be_empty
    end
  end

  describe "#tags_for_saving" do
    it "returns empty array if input is nil" do
      expect(described_class.tags_for_saving(nil, guardian)).to eq([])
    end

    it "returns empty array if input is empty" do
      expect(described_class.tags_for_saving([], guardian)).to eq([])
    end

    it "returns empty array if can't tag topics" do
      guardian.stubs(:can_tag_topics?).returns(false)
      expect(described_class.tags_for_saving(["newtag"], guardian)).to eq([])
    end

    describe "can tag topics but not create tags" do
      before do
        guardian.stubs(:can_create_tag?).returns(false)
        guardian.stubs(:can_tag_topics?).returns(true)
      end

      it "returns empty array if all tags are new" do
        expect(described_class.tags_for_saving(%w[newtag newtagplz], guardian)).to eq([])
      end

      it "returns only existing tag names" do
        Fabricate(:tag, name: "oldtag")
        Fabricate(:tag, name: "oldTag2")
        expect(
          described_class.tags_for_saving(%w[newtag oldtag oldtag2], guardian),
        ).to contain_exactly("oldtag", "oldTag2")
      end
    end

    describe "can tag topics and create tags" do
      before do
        guardian.stubs(:can_create_tag?).returns(true)
        guardian.stubs(:can_tag_topics?).returns(true)
      end

      it "returns given tag names if can create new tags and tag topics" do
        expect(described_class.tags_for_saving(%w[newtag1 newtag2], guardian).try(:sort)).to eq(
          %w[newtag1 newtag2],
        )
      end

      it "only sanitizes new tags" do
        # for backwards compat
        Tag.new(name: "math=fun").save(validate: false)
        expect(
          described_class.tags_for_saving(%w[math=fun fun*2@gmail.com], guardian).try(:sort),
        ).to eq(%w[math=fun fun2gmail.com].sort)
      end
    end

    describe "clean_tag" do
      it "downcases new tags if setting enabled" do
        expect(DiscourseTagging.clean_tag("HeLlO")).to eq("hello")

        SiteSetting.force_lowercase_tags = false
        expect(DiscourseTagging.clean_tag("HeLlO")).to eq("HeLlO")
      end

      it "removes zero-width spaces" do
        expect(DiscourseTagging.clean_tag("hel\ufefflo")).to eq("hello")
      end

      it "allows periods in the middle of tag names" do
        expect(DiscourseTagging.clean_tag("node.js")).to eq("node.js")
        expect(DiscourseTagging.clean_tag(".node.js.")).to eq("node.js")
      end

      it "removes multiple consecutive dashes" do
        expect(DiscourseTagging.clean_tag("hello---world")).to eq("hello-world")
        expect(DiscourseTagging.clean_tag("Finances & Accounting")).to eq("finances-accounting")
      end
    end

    describe "with plugin modifiers" do
      let!(:plugin) { Plugin::Instance.new }
      let!(:modifier) { :tags_for_saving }

      let!(:modify_tag_names_block) do
        Proc.new { |saving_tags, tag_names, guardian, opts| saving_tags.map! { |t| "plugin-#{t}" } }
      end

      let!(:add_tag_block) do
        Proc.new { |saving_tags, tag_names, guardian, opts| saving_tags << "added-by-plugin" }
      end

      let!(:remove_tag_block) do
        Proc.new do |saving_tags, tag_names, guardian, opts|
          saving_tags.delete_if { |t| t == "tag2" }
        end
      end

      it "allows plugins to modify tag names before saving" do
        DiscoursePluginRegistry.register_modifier(plugin, modifier, &modify_tag_names_block)

        expect(described_class.tags_for_saving(%w[tag1 tag2], guardian).try(:sort)).to eq(
          %w[plugin-tag1 plugin-tag2].sort,
        )
      ensure
        DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &modify_tag_names_block)
      end

      it "allows plugins to add tag names before saving" do
        DiscoursePluginRegistry.register_modifier(plugin, modifier, &add_tag_block)

        expect(described_class.tags_for_saving(%w[tag1 tag2], guardian).try(:sort)).to eq(
          %w[tag1 tag2 added-by-plugin].sort,
        )
      ensure
        DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &add_tag_block)
      end

      it "allows plugins to remove tag names before saving" do
        DiscoursePluginRegistry.register_modifier(plugin, modifier, &remove_tag_block)

        expect(described_class.tags_for_saving(%w[tag1 tag2 tag3], guardian).try(:sort)).to eq(
          %w[tag1 tag3].sort,
        )
      ensure
        DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &remove_tag_block)
      end
    end
  end

  describe "Tag in multiple tag groups" do
    fab!(:parent, :tag)
    fab!(:child, :tag)
    fab!(:no_show_tag, :tag)

    fab!(:no_show_tag_group) do
      Fabricate(:tag_group, permissions: { "everyone" => 1 }, tag_names: [no_show_tag.name])
    end

    fab!(:child_tag_group) do
      Fabricate(
        :tag_group,
        permissions: {
          "everyone" => 1,
        },
        tag_names: [child.name, no_show_tag.name],
        parent_tag_id: parent.id,
      )
    end

    fab!(:parent_tag_group) do
      Fabricate(:tag_group, permissions: { "everyone" => 1 }, tag_names: [parent.name])
    end

    fab!(:category) do
      Fabricate(:category, allowed_tag_groups: [parent_tag_group.name, child_tag_group.name])
    end

    # this test is to make sure that the parent tag is the only one returned when the child tag is also in a tag group
    # allowed in the category
    it "returns only the parent tag" do
      tags =
        DiscourseTagging.filter_allowed_tags(
          Guardian.new(user),
          selected_tags: nil,
          for_input: true,
          category: category,
          term: "",
        ).map(&:name)

      expect(tags).to include(parent.name)
      expect(tags).not_to include(child.name)
      expect(tags).not_to include(no_show_tag.name)
    end
  end

  describe "staff_tag_names" do
    fab!(:tag)

    fab!(:staff_tag, :tag)
    fab!(:other_staff_tag, :tag)

    let!(:staff_tag_group) do
      Fabricate(
        :tag_group,
        permissions: {
          "staff" => 1,
          "everyone" => 3,
        },
        tag_names: [staff_tag.name],
      )
    end

    it "returns all staff tags" do
      expect(DiscourseTagging.staff_tag_names).to contain_exactly(staff_tag.name)

      staff_tag_group.update(tag_names: [staff_tag.name, other_staff_tag.name])
      expect(DiscourseTagging.staff_tag_names).to contain_exactly(
        staff_tag.name,
        other_staff_tag.name,
      )

      staff_tag_group.update(tag_names: [other_staff_tag.name])
      expect(DiscourseTagging.staff_tag_names).to contain_exactly(other_staff_tag.name)
    end
  end

  describe ".editable_synonym_ids" do
    it "returns only tags the guardian can edit" do
      SiteSetting.edit_tags_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      restricted_tag = Fabricate(:tag)
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [restricted_tag])

      editable_ids =
        DiscourseTagging.editable_synonym_ids(Tag.where(id: [tag1.id, restricted_tag.id]), guardian)

      expect(editable_ids).to contain_exactly(tag1.id)
    end
  end

  describe "#add_or_create_synonyms" do
    it "can add an existing tag" do
      expect {
        expect(DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag2.name])).to eq(
          true,
        )
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2])
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "can add an existing tag by ID" do
      expect {
        expect(DiscourseTagging.add_or_create_synonyms(tag1, synonym_tag_ids: [tag2.id])).to eq(
          true,
        )
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2])
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "can add an existing tag when both tags added to same topic" do
      topic = Fabricate(:topic, tags: [tag1, tag2, tag3])
      expect {
        expect(DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag2.name])).to eq(
          true,
        )
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2])
      expect_same_tag_names(topic.reload.tags, [tag1, tag3])
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "can add existing tag with wrong case" do
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag2.name.upcase]),
        ).to eq(true)
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2])
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "removes target tag name from synonyms if present" do
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag1.name, tag2.name]),
        ).to eq(true)
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2])
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "ignores target tag ID passed in synonym_tag_ids" do
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(
            tag1,
            synonym_tag_ids: [tag1.id, tag2.id],
            new_synonym_names: [],
          ),
        ).to eq(true)
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2])
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "replaces topic synonym tags with target tag" do
      tag4, tag5 = 2.times.collect { Fabricate(:tag) }
      topic = Fabricate(:topic, tags: [tag2, tag3, tag4])
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag2.name, tag3.name]),
        ).to eq(true)
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2, tag3])
      expect_same_tag_names(topic.reload.tags, [tag1, tag4])
      expect(tag5.reload).to be_present
    end

    it "can create new tags" do
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: ["synonym1"]),
        ).to eq(true)
      }.to change { Tag.count }.by(1)
      s = Tag.where_name("synonym1").first
      expect_same_tag_names(tag1.reload.synonyms, [s])
      expect(s.target_tag).to eq(tag1)
    end

    it "generates slug for new tags" do
      DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: ["synonym1"])
      s = Tag.where_name("synonym1").first
      expect(s.slug).to eq("synonym1")
    end

    it "can add existing and new tags" do
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag2.name, "synonym1"]),
        ).to eq(true)
      }.to change { Tag.count }.by(1)
      s = Tag.where_name("synonym1").first
      expect_same_tag_names(tag1.reload.synonyms, [tag2, s])
      expect(s.target_tag).to eq(tag1)
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "can add existing tags by ID and new tags by name" do
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(
            tag1,
            synonym_tag_ids: [tag2.id],
            new_synonym_names: ["synonym1"],
          ),
        ).to eq(true)
      }.to change { Tag.count }.by(1)
      s = Tag.where_name("synonym1").first
      expect_same_tag_names(tag1.reload.synonyms, [tag2, s])
      expect(s.target_tag).to eq(tag1)
      expect(tag2.reload.target_tag).to eq(tag1)
    end

    it "can change a synonym's target tag" do
      synonym = Fabricate(:tag, name: "synonym1", target_tag: tag1)
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(tag2, new_synonym_names: [synonym.name]),
        ).to eq(true)
      }.to_not change { Tag.count }
      expect_same_tag_names(tag2.reload.synonyms, [synonym])
      expect(tag1.reload.synonyms.count).to eq(0)
      expect(synonym.reload.target_tag).to eq(tag2)
    end

    it "doesn't allow tags that have synonyms to become synonyms" do
      tag2.synonyms << Fabricate(:tag)
      value = DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag2.name])
      expect(value).to be_a(Hash)
      expect(value).to have_key(tag2.name)
      expect(tag1.reload.synonyms.count).to eq(0)
      expect(tag2.reload.synonyms.count).to eq(1)
    end

    it "changes tag of topics" do
      topic = Fabricate(:topic, tags: [tag2])
      expect(DiscourseTagging.add_or_create_synonyms(tag1, new_synonym_names: [tag2.name])).to eq(
        true,
      )
      expect_same_tag_names(topic.reload.tags, [tag1])

      tag1.reload

      expect(tag1.public_topic_count).to eq(1)
      expect(tag1.staff_topic_count).to eq(1)

      tag2.reload

      expect(tag2.public_topic_count).to eq(0)
      expect(tag2.staff_topic_count).to eq(0)
    end

    it "returns true for empty inputs" do
      expect(DiscourseTagging.add_or_create_synonyms(tag1)).to eq(true)
      expect(
        DiscourseTagging.add_or_create_synonyms(tag1, synonym_tag_ids: [], new_synonym_names: []),
      ).to eq(true)
      expect(tag1.reload.synonyms.count).to eq(0)
    end

    it "deduplicates when same tag passed as both ID and name" do
      expect {
        expect(
          DiscourseTagging.add_or_create_synonyms(
            tag1,
            synonym_tag_ids: [tag2.id],
            new_synonym_names: [tag2.name],
          ),
        ).to eq(true)
      }.to_not change { Tag.count }
      expect_same_tag_names(tag1.reload.synonyms, [tag2])
      expect(tag2.reload.target_tag).to eq(tag1)
    end
  end

  describe "synonym visibility, error redaction, and mandatory parent permissions" do
    fab!(:hidden_tag) { Fabricate(:tag, name: "secret-staff") }
    fab!(:hidden_synonym) { Fabricate(:tag, name: "secret-alias", target_tag: hidden_tag) }
    fab!(:staff_group) do
      Fabricate(:tag_group, tags: [hidden_tag], permissions: { "staff" => :full })
    end
    fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
    fab!(:private_cat_tag) { Fabricate(:tag, name: "private-cat-tag") }
    fab!(:private_cat_synonym) do
      Fabricate(:tag, name: "private-cat-alias", target_tag: private_cat_tag)
    end

    before { CategoryTag.create!(category: private_category, tag: private_cat_tag) }

    it "inherits target visibility for synonyms in visible_tags, hidden_tag_names, and filter_visible" do
      visible_names = DiscourseTagging.visible_tags(guardian).pluck(:name)
      expect(visible_names).not_to include(
        hidden_tag.name,
        hidden_synonym.name,
        private_cat_tag.name,
        private_cat_synonym.name,
      )
      expect(DiscourseTagging.hidden_tag_names(guardian)).to include(
        hidden_tag.name,
        hidden_synonym.name,
      )
      expect(
        DiscourseTagging.filter_visible(
          Tag.where(id: [hidden_synonym.id, private_cat_synonym.id]),
          guardian,
        ),
      ).to be_empty
    end

    it "redacts hidden tag names in restricted, one-per-topic, and required-group errors" do
      topic = Fabricate(:topic, user:)
      expect(DiscourseTagging.tag_topic_by_names(topic, guardian, [hidden_tag.name])).to eq(false)
      expect(topic.errors.full_messages.join).to eq(
        I18n.t("tags.restricted_tag_disallowed_without_names"),
      )

      topic2 = Fabricate(:topic, user:)
      expect(DiscourseTagging.tag_topic_by_names(topic2, guardian, [hidden_synonym.name])).to eq(
        false,
      )
      expect(topic2.errors.full_messages.join).not_to include(hidden_tag.name)

      hidden_exclusive = Fabricate(:tag, name: "secret-exclusive")
      public_group = Fabricate(:tag_group, tags: [tag1], permissions: { "everyone" => :full })
      Fabricate(:category, allowed_tag_groups: [public_group.name])
      exclusive_group =
        Fabricate(
          :tag_group,
          one_per_topic: true,
          tags: [hidden_exclusive, tag1],
          permissions: {
            "staff" => :full,
          },
        )
      topic3 = Fabricate(:topic, user:, tags: [hidden_exclusive])
      expect(DiscourseTagging.tag_topic_by_names(topic3, Guardian.new(user), [tag1.name])).to eq(
        false,
      )
      expect(topic3.errors.full_messages.join).to eq(
        I18n.t("tags.limited_to_one_tag_from_group_without_names"),
      )
      expect(topic3.errors.full_messages.join).not_to include(hidden_exclusive.name)

      category =
        Fabricate(
          :category,
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: exclusive_group, min_count: 1),
          ],
        )
      topic4 = Fabricate(:topic, user:, category:)
      expect(DiscourseTagging.tag_topic_by_names(topic4, Guardian.new(user), [tag2.name])).to eq(
        false,
      )
      expect(topic4.errors.full_messages.join).not_to include(
        hidden_exclusive.name,
        exclusive_group.name,
      )
      expect(topic4.errors.full_messages.join).to eq(I18n.t("tags.minimum_required_tags", count: 1))

      restricted_cat = Fabricate(:category, allowed_tags: [tag1.name], allow_global_tags: false)
      topic5 = Fabricate(:topic, user:, tags: [hidden_tag])
      expect(
        DiscourseTagging.validate_category_restricted_tags(
          guardian,
          topic5,
          restricted_cat,
          [hidden_tag.name],
        ),
      ).to eq(false)
      expect(topic5.errors.full_messages.join).to eq(I18n.t("tags.forbidden.invalid", count: 1))
      expect(topic5.errors.full_messages.join).not_to include(hidden_tag.name)
    end

    it "blocks auto-added mandatory parent tags that are restricted by tag group or category" do
      readonly_parent = Fabricate(:tag, name: "readonly-parent")
      Fabricate(
        :tag_group,
        tags: [readonly_parent],
        permissions: {
          "staff" => :full,
          "everyone" => :readonly,
        },
      )
      child_of_readonly = Fabricate(:tag, name: "child-readonly")
      Fabricate(:tag_group, tags: [child_of_readonly], parent_tag_id: readonly_parent.id)

      child_of_hidden = Fabricate(:tag, name: "child-hidden")
      Fabricate(:tag_group, tags: [child_of_hidden], parent_tag_id: hidden_tag.id)

      child_of_private_cat = Fabricate(:tag, name: "child-private-cat")
      Fabricate(:tag_group, tags: [child_of_private_cat], parent_tag_id: private_cat_tag.id)

      mid_parent = Fabricate(:tag, name: "mid-parent")
      Fabricate(:tag_group, tags: [mid_parent], parent_tag_id: hidden_tag.id)
      grandchild = Fabricate(:tag, name: "grandchild-hidden")
      Fabricate(:tag_group, tags: [grandchild], parent_tag_id: mid_parent.id)

      [child_of_readonly, child_of_hidden, child_of_private_cat, grandchild].each do |child|
        topic = Fabricate(:topic, user:)
        expect(DiscourseTagging.tag_topic_by_names(topic, guardian, [child.name])).to eq(false)
        expect(topic.reload.tags).to be_empty
        expect(topic.errors.full_messages.join).not_to include(
          hidden_tag.name,
          private_cat_tag.name,
        )
      end

      staff_topic = Fabricate(:topic, user: admin)
      expect(
        DiscourseTagging.tag_topic_by_names(staff_topic, admin_guardian, [child_of_hidden.name]),
      ).to eq(true)
      expect(staff_topic.reload.tags).to contain_exactly(child_of_hidden, hidden_tag)
    end
  end
end
