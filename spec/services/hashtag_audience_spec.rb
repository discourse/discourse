# frozen_string_literal: true

RSpec.describe HashtagAudience do
  fab!(:admin)
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
  fab!(:group_a, :group)
  fab!(:group_b, :group)
  fab!(:public_category) { Fabricate(:category, name: "Public", slug: "public-cat") }
  fab!(:group_a_category) do
    Fabricate(:private_category, group: group_a, name: "Team A", slug: "team-a")
  end
  fab!(:group_b_category) do
    Fabricate(:private_category, group: group_b, name: "Team B", slug: "team-b")
  end
  fab!(:shared_category) do
    category = Fabricate(:category, name: "Shared Team", slug: "shared-team", read_restricted: true)
    Fabricate(:category_group, category:, group: group_a)
    Fabricate(:category_group, category:, group: group_b)
    category
  end
  fab!(:admins_only_category) do
    Fabricate(:category, name: "Admins Only", slug: "admins-only", read_restricted: true)
  end
  fab!(:staff_category) do
    Fabricate(:private_category, group: Group[:staff], name: "Staff Lounge", slug: "staff-lounge")
  end

  before { SiteSetting.tagging_enabled = true }

  describe "PrettyText.cook" do
    it "keeps private categories and hidden tags raw in public topics authored by an admin" do
      hidden_tag = Fabricate(:tag, name: "internal-tag")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tags: [hidden_tag])
      public_tag = Fabricate(:tag, name: "open-tag")

      post =
        create_post(
          user: admin,
          category: public_category,
          raw:
            "Check ##{public_category.slug} ##{public_tag.name} ##{group_a_category.slug} ##{hidden_tag.name}.",
        )

      expect(post.cooked).to include(public_category.name, public_tag.name)
      expect(post.cooked).not_to include(group_a_category.name)
      expect(post.cooked).to include(
        %(<span class="hashtag-raw">##{group_a_category.slug}</span>),
        %(<span class="hashtag-raw">##{hidden_tag.name}</span>),
      )
    end

    it "resolves resources visible to a single-group restricted category while hiding others" do
      post =
        create_post(
          user: admin,
          category: group_a_category,
          raw:
            "##{group_a_category.slug} ##{shared_category.slug} ##{group_b_category.slug} ##{admins_only_category.slug}",
        )

      expect(post.cooked).to include(group_a_category.name, shared_category.name)
      expect(post.cooked).not_to include(group_b_category.name, admins_only_category.name)
    end

    it "intersects allowed groups in a multi-group restricted category" do
      post =
        create_post(
          user: admin,
          category: shared_category,
          raw:
            "##{shared_category.slug} ##{group_a_category.slug} ##{group_b_category.slug} ##{staff_category.slug}",
        )

      expect(post.cooked).to include(shared_category.name)
      expect(post.cooked).not_to include(
        group_a_category.name,
        group_b_category.name,
        staff_category.name,
      )
    end

    it "allows staff categories inside staff topics while keeping admins-only categories raw" do
      post =
        create_post(
          user: admin,
          category: staff_category,
          raw: "##{staff_category.slug} ##{admins_only_category.slug}",
        )

      expect(post.cooked).to include(staff_category.name)
      expect(post.cooked).not_to include(admins_only_category.name)
    end

    it "allows admins-only categories inside admins-only topics" do
      post =
        create_post(
          user: admin,
          category: admins_only_category,
          raw: "##{admins_only_category.slug} ##{group_a_category.slug}",
        )

      expect(post.cooked).to include(admins_only_category.name, group_a_category.name)
    end

    it "keeps private categories raw in a private message when a participant lacks access" do
      post =
        create_post(
          user: admin,
          archetype: Archetype.private_message,
          target_usernames: [user.username],
          raw: "##{group_a_category.slug} ##{public_category.slug}",
        )

      expect(post.cooked).to include(public_category.name)
      expect(post.cooked).not_to include(group_a_category.name)
    end

    it "resolves a private category in a private message when every participant can see it" do
      group_a.add(user)

      post =
        create_post(
          user: admin,
          archetype: Archetype.private_message,
          target_usernames: [user.username],
          raw: "##{group_a_category.slug} ##{group_b_category.slug}",
        )

      expect(post.cooked).to include(group_a_category.name)
      expect(post.cooked).not_to include(group_b_category.name)
    end

    it "scopes by topic_id even when an admin user_id is passed" do
      topic = Fabricate(:topic, user: admin, category: public_category)
      cooked =
        PrettyText.cook(
          "##{public_category.slug} ##{group_a_category.slug}",
          topic_id: topic.id,
          user_id: admin.id,
        )

      expect(cooked).to include(public_category.name)
      expect(cooked).not_to include(group_a_category.name)
    end

    it "falls back to public visibility when topic_id does not exist" do
      cooked =
        PrettyText.cook(
          "##{public_category.slug} ##{group_a_category.slug}",
          topic_id: -999,
          user_id: admin.id,
        )

      expect(cooked).to include(public_category.name)
      expect(cooked).not_to include(group_a_category.name)
    end

    it "resolves the destination audience once across multiple hashtags in a single cook" do
      topic = Fabricate(:topic, user: admin, category: group_a_category)
      one_hashtag_queries =
        track_sql_queries do
          PrettyText.cook("##{public_category.slug}", topic_id: topic.id, user_id: admin.id)
        end

      cooked = nil
      three_hashtag_queries =
        track_sql_queries do
          cooked =
            PrettyText.cook(
              "##{public_category.slug} ##{group_a_category.slug} ##{group_b_category.slug}",
              topic_id: topic.id,
              user_id: admin.id,
            )
        end

      category_group_query = ->(query) { query.include?("FROM \"category_groups\"") }
      expect(three_hashtag_queries.count(&category_group_query)).to eq(
        one_hashtag_queries.count(&category_group_query),
      )
      expect(cooked).to include(public_category.name, group_a_category.name)
      expect(cooked).not_to include(group_b_category.name)
    end
  end

  describe ".from_group_sets" do
    it "falls back to trust level 0 when group sets exceed MAX_GROUP_SETS" do
      many_sets = (1..(described_class::MAX_GROUP_SETS + 1)).map { |id| [id] }
      audience = described_class.from_group_sets(many_sets)

      expect(audience).not_to be_anonymous
      expect(audience.group_id_sets).to eq([[Group::AUTO_GROUPS[:trust_level_0]]])
    end
  end
end
