# frozen_string_literal: true

RSpec.describe HashtagAudience do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
  fab!(:group_a, :group)
  fab!(:group_b, :group)
  fab!(:public_category) { Fabricate(:category, name: "Public", slug: "public-cat") }
  fab!(:group_a_category) do
    Fabricate(:private_category, group: group_a, name: "Group A Secret", slug: "group-a-secret")
  end
  fab!(:group_b_category) do
    Fabricate(:private_category, group: group_b, name: "Group B Secret", slug: "group-b-secret")
  end
  fab!(:shared_category) do
    cat = Fabricate(:category, name: "Shared Secret", slug: "shared-secret", read_restricted: true)
    Fabricate(:category_group, category: cat, group: group_a)
    Fabricate(:category_group, category: cat, group: group_b)
    cat
  end
  fab!(:admins_only_category) do
    Fabricate(:category, name: "Admins Only", slug: "admins-only", read_restricted: true)
  end
  fab!(:staff_category) do
    Fabricate(:private_category, group: Group[:staff], name: "Staff Lounge", slug: "staff-lounge")
  end

  before { SiteSetting.tagging_enabled = true }

  describe "destination audience cooking" do
    it "keeps private categories and hidden tags raw in public topics even when authored by an admin" do
      hidden_tag = Fabricate(:tag, name: "secret-tag")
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
      expect(post.cooked).to include(%(<span class="hashtag-raw">##{group_a_category.slug}</span>))
      expect(post.cooked).to include(%(<span class="hashtag-raw">##{hidden_tag.name}</span>))
    end

    it "resolves only resources visible to every allowed group of a restricted category" do
      post_a =
        create_post(
          user: admin,
          category: group_a_category,
          raw:
            "##{group_a_category.slug} ##{shared_category.slug} ##{group_b_category.slug} ##{admins_only_category.slug}",
        )

      expect(post_a.cooked).to include(group_a_category.name, shared_category.name)
      expect(post_a.cooked).not_to include(group_b_category.name, admins_only_category.name)

      post_shared =
        create_post(
          user: admin,
          category: shared_category,
          raw:
            "##{shared_category.slug} ##{group_a_category.slug} ##{group_b_category.slug} ##{staff_category.slug}",
        )

      expect(post_shared.cooked).to include(shared_category.name)
      expect(post_shared.cooked).not_to include(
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

    it "intersects participant visibility in private messages" do
      pm_mixed =
        create_post(
          user: admin,
          archetype: Archetype.private_message,
          target_usernames: [user.username],
          raw: "##{group_a_category.slug} ##{public_category.slug}",
        )

      expect(pm_mixed.cooked).to include(public_category.name)
      expect(pm_mixed.cooked).not_to include(group_a_category.name)

      group_a.add(user)
      pm_shared =
        create_post(
          user: admin,
          archetype: Archetype.private_message,
          target_usernames: [user.username],
          raw: "##{group_a_category.slug} ##{group_b_category.slug}",
        )

      expect(pm_shared.cooked).to include(group_a_category.name)
      expect(pm_shared.cooked).not_to include(group_b_category.name)
    end

    it "automatically scopes PrettyText.cook by topic_id even when called with an admin user_id" do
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

    it "fails closed when topic_id does not exist" do
      cooked =
        PrettyText.cook(
          "##{public_category.slug} ##{group_a_category.slug}",
          topic_id: -999,
          user_id: admin.id,
        )

      expect(cooked).to include(public_category.name)
      expect(cooked).not_to include(group_a_category.name)
    end

    it "fails closed to public visibility when an audience exceeds MAX_AUDIENCE_GUARDIANS" do
      many_groups = (1..(HashtagAudience::MAX_AUDIENCE_GUARDIANS + 1)).to_a
      guardians = HashtagAudience.guardians_for(HashtagAudience.for_groups(many_groups))

      expect(guardians.size).to eq(1)
      expect(guardians.first).to be_anonymous
    end

    it "caches resolved audience guardians across multiple hashtags in a single cook" do
      topic = Fabricate(:topic, user: admin, category: group_a_category)
      allow(HashtagAudience).to receive(:guardians_for).and_call_original

      cooked =
        PrettyText.cook(
          "##{public_category.slug} ##{group_a_category.slug} ##{group_b_category.slug}",
          topic_id: topic.id,
        )

      expect(HashtagAudience).to have_received(:guardians_for).once
      expect(cooked).to include(public_category.name, group_a_category.name)
      expect(cooked).not_to include(group_b_category.name)
    end
  end
end
