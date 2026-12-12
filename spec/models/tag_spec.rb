# frozen_string_literal: true

RSpec.describe Tag do
  let(:tag) { Fabricate(:tag) }
  let(:tag2) { Fabricate(:tag) }
  let(:topic) { Fabricate(:topic, tags: [tag]) }

  fab!(:user)

  before do
    SiteSetting.tagging_enabled = true
    SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
  end

  describe "Associations" do
    it "deletes associated sidebar_section_links when the tag is destroyed" do
      tag_sidebar_section_link = Fabricate(:tag_sidebar_section_link)
      tag_sidebar_section_link_2 =
        Fabricate(:tag_sidebar_section_link, linkable: tag_sidebar_section_link.linkable)

      expect { tag_sidebar_section_link.linkable.destroy! }.to change {
        SidebarSectionLink.count
      }.by(-2)
      expect(
        SidebarSectionLink.where(
          id: [tag_sidebar_section_link.id, tag_sidebar_section_link_2.id],
        ).count,
      ).to eq(0)
    end
  end

  describe "new" do
    subject(:tag) { Fabricate.build(:tag) }

    it "triggers a extensibility event" do
      event = DiscourseEvent.track_events { tag.save! }.last

      expect(event[:event_name]).to eq(:tag_created)
      expect(event[:params].first).to eq(tag)
    end

    it "prevents case-insensitive duplicates" do
      Fabricate.build(:tag, name: "hello").save!
      expect { Fabricate.build(:tag, name: "hElLo").save! }.to raise_error(
        ActiveRecord::RecordInvalid,
      )
    end

    it 'does not allow creation of tag with name in "RESERVED_TAGS"' do
      expect { Fabricate.build(:tag, name: "None").save! }.to raise_error(
        ActiveRecord::RecordInvalid,
      )
    end
  end

  describe "destroy" do
    subject(:tag) { Fabricate(:tag) }

    it "triggers a extensibility event" do
      event = DiscourseEvent.track_events { tag.destroy! }.last

      expect(event[:event_name]).to eq(:tag_destroyed)
      expect(event[:params].first).to eq(tag)
    end

    it "removes it from its tag group" do
      tag_group = Fabricate(:tag_group, tags: [tag])
      expect { tag.destroy }.to change { TagGroupMembership.count }.by(-1)
      expect(tag_group.reload.tags).to be_empty
    end
  end

  it "can delete tags on deleted topics" do
    topic.trash!
    expect { tag.destroy }.to change { Tag.count }.by(-1)
  end

  describe "#top_tags" do
    # Leaves out the counts, which only the count spec checks.
    def top_tags(**opts)
      Tag.top_tags(**opts).map { |tag| tag.except(:count) }
    end

    context "when nothing has been tagged" do
      let!(:tags) { Fabricate.times(3, :tag) }

      it "returns nothing" do
        expect(top_tags.sort).to be_empty
      end
    end

    context "when something has been tagged" do
      let!(:tagged_topic) { Fabricate(:topic) }
      let!(:tags) { Fabricate.times(3, :tag, topics: [tagged_topic]) }

      it "returns all tags" do
        expect(top_tags).to contain_exactly(
          *tags.map { |t| { id: t.id, name: t.name, slug: t.slug } },
        )
      end

      it "adds a tag's description when it has one, up to 201 characters" do
        tags[0].update!(description: "x" * 300)
        tags[1].update!(description: "Loud music")
        expected = [
          { id: tags[0].id, name: tags[0].name, slug: tags[0].slug, description: "x" * 201 },
          { id: tags[1].id, name: tags[1].name, slug: tags[1].slug, description: "Loud music" },
          { id: tags[2].id, name: tags[2].name, slug: tags[2].slug },
        ]

        expect(top_tags).to contain_exactly(*expected)

        SiteSetting.content_localization_enabled = true
        expect(top_tags).to contain_exactly(*expected)
      end

      it "adds each tag's topic count, counted as the tag search counts it" do
        tags[0].update_columns(public_topic_count: 3, staff_topic_count: 5)
        count_for = ->(guardian) do
          Tag.top_tags(guardian:).find { |tag| tag[:id] == tags[0].id }[:count]
        end

        expect(count_for.(Guardian.new)).to eq(3)
        expect(count_for.(Guardian.new(Fabricate(:admin)))).to eq(5)
      end
    end

    context "with categories" do
      let(:tags) { Fabricate.times(4, :tag) }
      let(:category1) { Fabricate(:category) }
      let(:private_category) { Fabricate(:category) }
      let!(:topics) do
        [
          Fabricate(:topic, category: category1, tags: [tags[0]]),
          Fabricate(:topic, tags: [tags[1]]),
          Fabricate(:topic, category: private_category, tags: [tags[2]]),
        ]
      end

      before do
        private_category.set_permissions(admins: :full)
        private_category.save!
      end

      it "works correctly" do
        expect(top_tags(category: category1)).to eq(
          [{ id: tags[0].id, name: tags[0].name, slug: tags[0].slug }],
        )
        expect(top_tags(guardian: Guardian.new(Fabricate(:admin)))).to contain_exactly(
          { id: tags[0].id, name: tags[0].name, slug: tags[0].slug },
          { id: tags[1].id, name: tags[1].name, slug: tags[1].slug },
          { id: tags[2].id, name: tags[2].name, slug: tags[2].slug },
        )
        expect(
          top_tags(category: private_category, guardian: Guardian.new(Fabricate(:admin))),
        ).to eq([{ id: tags[2].id, name: tags[2].name, slug: tags[2].slug }])

        expect(top_tags).to contain_exactly(
          { id: tags[0].id, name: tags[0].name, slug: tags[0].slug },
          { id: tags[1].id, name: tags[1].name, slug: tags[1].slug },
        )
        expect(top_tags(category: private_category)).to be_empty

        sub_category = Fabricate(:category, parent_category_id: category1.id)
        Fabricate(:topic, category: sub_category, tags: [tags[1]])
        expect(top_tags(category: category1)).to contain_exactly(
          { id: tags[0].id, name: tags[0].name, slug: tags[0].slug },
          { id: tags[1].id, name: tags[1].name, slug: tags[1].slug },
        )
      end
    end

    context "with category-specific tags" do
      let(:tags) { Fabricate.times(3, :tag) }
      let(:category1) { Fabricate(:category, tags: [tags[0]]) } # only one tag allowed in this category
      let(:category2) { Fabricate(:category) }
      let!(:topics) do
        [
          Fabricate(:topic, category: category1, tags: [tags[0]]),
          Fabricate(:topic, category: category2, tags: [tags[1], tags[2]]),
          Fabricate(:topic, tags: [tags[2]]), # uncategorized
        ]
      end

      it "for category with restricted tags, lists those tags" do
        expect(top_tags(category: category1)).to eq(
          [{ id: tags[0].id, name: tags[0].name, slug: tags[0].slug }],
        )
      end

      it "for category without tags, lists allowed tags" do
        expect(top_tags(category: category2)).to contain_exactly(
          { id: tags[1].id, name: tags[1].name, slug: tags[1].slug },
          { id: tags[2].id, name: tags[2].name, slug: tags[2].slug },
        )
      end

      it "for no category arg, lists all tags" do
        expect(top_tags).to contain_exactly(
          { id: tags[2].id, name: tags[2].name, slug: tags[2].slug },
          { id: tags[0].id, name: tags[0].name, slug: tags[0].slug },
          { id: tags[1].id, name: tags[1].name, slug: tags[1].slug },
        )
      end
    end

    context "with hidden tags" do
      fab!(:moderator)
      let(:hidden_tag) { Fabricate(:tag, name: "hidden") }
      let!(:staff_tag_group) do
        Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      end
      let!(:topic2) { Fabricate(:topic, tags: [tag, hidden_tag]) }

      it "returns all tags to staff" do
        expect(top_tags(guardian: Guardian.new(Fabricate(:admin)))).to include(
          { id: hidden_tag.id, name: hidden_tag.name, slug: hidden_tag.slug },
        )
      end

      it "doesn't return hidden tags to anon" do
        expect(top_tags).to_not include(
          { id: hidden_tag.id, name: hidden_tag.name, slug: hidden_tag.slug },
        )
      end

      it "doesn't return hidden tags to non-staff" do
        expect(top_tags(guardian: Guardian.new(Fabricate(:user)))).to_not include(
          { id: hidden_tag.id, name: hidden_tag.name, slug: hidden_tag.slug },
        )
      end

      it "doesn't return tags hidden from moderators to a moderator" do
        admin_only_tag = Fabricate(:tag, name: "admin-only")
        Fabricate(:tag_group, permissions: { "admins" => 1 }, tag_names: [admin_only_tag.name])
        Fabricate(:topic, tags: [admin_only_tag])

        expect(top_tags(guardian: Guardian.new(moderator))).to_not include(
          { id: admin_only_tag.id, name: admin_only_tag.name, slug: admin_only_tag.slug },
        )
      end
    end

    it "doesn't return synonyms" do
      target_tag = Fabricate(:tag)
      Fabricate(:topic, tags: [target_tag, Fabricate(:tag, target_tag: target_tag)])
      serialized_target_tag = { id: target_tag.id, name: target_tag.name, slug: target_tag.slug }

      expect(top_tags).to contain_exactly(serialized_target_tag)
      expect(top_tags(guardian: Guardian.new(Fabricate(:admin)))).to contain_exactly(
        serialized_target_tag,
      )
    end

    context "with numeric-only tag names" do
      it "uses id-tag fallback for empty slugs" do
        numeric_tag = Fabricate(:tag, name: "1")
        Fabricate(:topic, tags: [numeric_tag])
        expect(numeric_tag.slug).to eq("")

        result = Tag.top_tags
        entry = result.find { |t| t[:id] == numeric_tag.id }
        expect(entry[:slug]).to eq("#{numeric_tag.id}-tag")
      end
    end

    context "with localization" do
      let(:localized_tag) { Fabricate(:tag, name: "cats", locale: "en") }
      let!(:localization) do
        Fabricate(:tag_localization, tag: localized_tag, locale: "ja", name: "猫")
      end
      let!(:tagged_topic) { Fabricate(:topic, tags: [localized_tag]) }

      it "returns original names when localization disabled" do
        SiteSetting.content_localization_enabled = false
        I18n.locale = "ja"

        expect(top_tags).to include(
          { id: localized_tag.id, name: "cats", slug: localized_tag.slug },
        )
      end

      it "returns localized tag names independently of topic and post translation preferences" do
        SiteSetting.content_localization_enabled = true
        I18n.locale = "ja"
        user = Fabricate(:user, locale: "ja")
        user.user_option.update!(automatically_translate: false)

        expect(top_tags(guardian: Guardian.new(user))).to include(
          { id: localized_tag.id, name: "猫", slug: localized_tag.slug },
        )
      end

      it "returns original name when tag is in user locale" do
        SiteSetting.content_localization_enabled = true
        I18n.locale = "en"
        Fabricate(:tag_localization, tag: localized_tag, locale: "en", name: "felines")

        expect(top_tags).to include(
          { id: localized_tag.id, name: "cats", slug: localized_tag.slug },
        )
      end

      it "returns original name when the tag source locale is missing" do
        SiteSetting.content_localization_enabled = true
        I18n.locale = "ja"
        localized_tag.update!(locale: nil)

        expect(top_tags).to contain_exactly(
          { id: localized_tag.id, name: localized_tag.name, slug: localized_tag.slug },
        )
      end

      it "falls back to original name when no localization exists for user's locale" do
        SiteSetting.content_localization_enabled = true
        I18n.locale = "de"

        expect(top_tags).to include(
          { id: localized_tag.id, name: "cats", slug: localized_tag.slug },
        )
      end
    end
  end

  describe "#pm_tags" do
    let(:regular_user) { Fabricate(:trust_level_4) }
    let(:admin) { Fabricate(:admin) }
    let(:personal_message) do
      Fabricate(
        :private_message_topic,
        user: regular_user,
        topic_allowed_users: [
          Fabricate.build(:topic_allowed_user, user: regular_user),
          Fabricate.build(:topic_allowed_user, user: admin),
        ],
      )
    end

    let!(:personal_message_tags) do
      2.times { |i| Fabricate(:tag, topics: [personal_message], name: "tag-#{i}") }
    end

    it "returns nothing if user is not a staff" do
      expect(Tag.pm_tags(guardian: Guardian.new(regular_user))).to be_empty
    end

    it "returns nothing if pm_tags_allowed_for_groups setting is empty" do
      SiteSetting.pm_tags_allowed_for_groups = ""
      expect(Tag.pm_tags(guardian: Guardian.new(admin)).sort).to be_empty
    end

    it "returns all pm tags if user is a staff and pm tagging is enabled" do
      SiteSetting.pm_tags_allowed_for_groups = "1|2|3"
      tags = Tag.pm_tags(guardian: Guardian.new(admin), allowed_user: regular_user)
      expect(tags.length).to eq(2)
      expect(tags.map { |t| t[:name] }).to contain_exactly("tag-0", "tag-1")
    end
  end

  describe ".recently_used_by" do
    it "returns the user's tags, most recently used first" do
      older_tag = Fabricate(:tag)
      newer_tag = Fabricate(:tag)
      Fabricate(:topic, user: user, tags: [older_tag])
      Fabricate(:topic, user: user, tags: [newer_tag])

      expect(Tag.recently_used_by(user)).to eq([newer_tag.id, older_tag.id])
    end

    it "orders by the topic's creation date, not its id" do
      recent_tag = Fabricate(:tag)
      old_tag = Fabricate(:tag)
      Fabricate(:topic, user: user, tags: [recent_tag], created_at: 1.minute.ago)
      Fabricate(:topic, user: user, tags: [old_tag], created_at: 1.year.ago)

      expect(Tag.recently_used_by(user)).to eq([recent_tag.id, old_tag.id])
    end

    it "excludes tags from private messages" do
      Fabricate(:private_message_topic, user: user, tags: [Fabricate(:tag)])

      expect(Tag.recently_used_by(user)).to be_empty
    end

    it "excludes tags from deleted topics" do
      Fabricate(:topic, user: user, tags: [Fabricate(:tag)]).trash!

      expect(Tag.recently_used_by(user)).to be_empty
    end

    it "only considers the given number of most recent topics" do
      older_tag = Fabricate(:tag)
      newer_tag = Fabricate(:tag)
      Fabricate(:topic, user: user, tags: [older_tag])
      Fabricate(:topic, user: user, tags: [newer_tag])

      expect(Tag.recently_used_by(user, limit: 1)).to eq([newer_tag.id])
    end

    it "returns an empty array for a user with no topics" do
      expect(Tag.recently_used_by(user)).to eq([])
    end
  end

  describe ".ensure_consistency!" do
    it "excludes private-message topics" do
      topic
      Fabricate(:private_message_topic, tags: [tag])
      Tag.ensure_consistency!
      tag.reload
      expect(tag.staff_topic_count).to eq(1)
      expect(tag.public_topic_count).to eq(1)
    end

    it "updates Tag#topic_count and Tag#public_topic_count correctly" do
      tag = Fabricate(:tag, name: "tag1")
      tag2 = Fabricate(:tag, name: "tag2")
      tag3 = Fabricate(:tag, name: "tag3")
      group = Fabricate(:group)
      category = Fabricate(:category)
      private_category = Fabricate(:private_category, group: group)
      private_category2 = Fabricate(:private_category, group: group)

      _topic_with_tag = Fabricate(:topic, category: category, tags: [tag])

      _topic_with_tag_in_private_category =
        Fabricate(:topic, category: private_category, tags: [tag])

      _topic_with_tag2_in_private_category2 =
        Fabricate(:topic, category: private_category2, tags: [tag2])

      tag.update!(staff_topic_count: 123, public_topic_count: 456)
      tag2.update!(staff_topic_count: 123, public_topic_count: 456)
      tag3.update!(staff_topic_count: 123, public_topic_count: 456)

      Tag.ensure_consistency!

      tag.reload
      tag2.reload
      tag3.reload

      expect(tag.staff_topic_count).to eq(2)
      expect(tag.public_topic_count).to eq(1)
      expect(tag2.staff_topic_count).to eq(1)
      expect(tag2.public_topic_count).to eq(0)
      expect(tag3.staff_topic_count).to eq(0)
      expect(tag3.public_topic_count).to eq(0)
    end
  end

  describe ".browsable" do
    fab!(:admin)
    fab!(:browsable_tag, :tag)
    fab!(:hidden_tag, :tag)
    fab!(:synonym) { Fabricate(:tag, target_tag: browsable_tag) }
    fab!(:admin_tag_group) do
      Fabricate(:tag_group, permissions: { "admins" => 1 }, tag_names: [hidden_tag.name])
    end

    it "excludes synonyms, and tags the guardian is not allowed to see" do
      expect(Tag.browsable(Guardian.new)).to contain_exactly(browsable_tag)
      expect(Tag.browsable(Guardian.new(admin))).to contain_exactly(browsable_tag, hidden_tag)
    end
  end

  describe ".without_pm_only_tags" do
    fab!(:admin)
    fab!(:used_tag) { Fabricate(:tag, public_topic_count: 1, staff_topic_count: 1) }
    fab!(:pm_only_tag) { Fabricate(:tag, pm_topic_count: 1) }

    it "excludes tags only used in personal messages" do
      expect(Tag.without_pm_only_tags(Guardian.new)).to contain_exactly(used_tag)
      expect(Tag.without_pm_only_tags(Guardian.new(user))).to contain_exactly(used_tag)
    end

    it "keeps them for a guardian allowed to tag personal messages" do
      SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:admins]

      expect(Tag.without_pm_only_tags(Guardian.new(admin))).to contain_exactly(
        used_tag,
        pm_only_tag,
      )
    end
  end

  describe "unused tags scope" do
    let!(:tags) do
      [
        Fabricate(
          :tag,
          name: "used_publicly",
          staff_topic_count: 2,
          public_topic_count: 2,
          pm_topic_count: 0,
        ),
        Fabricate(
          :tag,
          name: "used_privately",
          staff_topic_count: 0,
          public_topic_count: 0,
          pm_topic_count: 3,
        ),
        Fabricate(
          :tag,
          name: "used_everywhere",
          staff_topic_count: 0,
          public_topic_count: 0,
          pm_topic_count: 3,
        ),
        Fabricate(
          :tag,
          name: "unused1",
          staff_topic_count: 0,
          public_topic_count: 0,
          pm_topic_count: 0,
        ),
        Fabricate(
          :tag,
          name: "unused2",
          staff_topic_count: 0,
          public_topic_count: 0,
          pm_topic_count: 0,
        ),
      ]
    end

    let(:tag_in_group) do
      Fabricate(
        :tag,
        name: "unused_in_group",
        public_topic_count: 0,
        staff_topic_count: 0,
        pm_topic_count: 0,
      )
    end
    let!(:tag_group) { Fabricate(:tag_group, tag_names: [tag_in_group.name]) }
    let!(:synonym_tag) { Fabricate(:tag, target_tag: tags.first) }

    it "returns the correct tags" do
      expect(Tag.unused.pluck(:name)).to contain_exactly("unused1", "unused2")
    end
  end

  describe "full_url" do
    let(:tag) { Fabricate(:tag, name: "🚀") }

    it "uses slug/id format" do
      expect(tag.full_url).to eq("http://test.localhost/tag/#{tag.id}-tag/#{tag.id}")
    end
  end

  describe "synonyms" do
    let(:synonym) { Fabricate(:tag, target_tag: tag) }

    it "can be a synonym for another tag" do
      expect(synonym).to be_synonym
      expect(synonym.target_tag).to eq(tag)
    end

    it "cannot have a synonym of a synonym" do
      synonym2 = Fabricate.build(:tag, target_tag: synonym)
      expect(synonym2).to_not be_valid
      expect(synonym2.errors[:target_tag_id]).to be_present
    end

    it "a tag with synonyms cannot become a synonym" do
      synonym
      tag.target_tag = Fabricate(:tag)
      expect(tag).to_not be_valid
      expect(tag.errors[:target_tag_id]).to be_present
    end

    it "can be added to a tag group" do
      tag_group = Fabricate(:tag_group, tags: [tag])
      synonym
      expect(tag_group.reload.tags).to include(synonym)
    end

    it "can be added to a category" do
      category = Fabricate(:category, tags: [tag])
      synonym
      expect(category.reload.tags).to include(synonym)
    end

    it "destroying a tag destroys its synonyms" do
      synonym
      expect { tag.destroy }.to change { Tag.count }.by(-2)
      expect(Tag.find_by_id(synonym.id)).to be_nil
    end

    it "can add a tag from the same tag group as a synonym" do
      tag_group = Fabricate(:tag_group, tags: [tag, tag2])
      tag2.update!(target_tag: tag)
      expect(tag_group.reload.tags).to include(tag2)
    end

    it "can add a tag restricted to the same category as a synonym" do
      category = Fabricate(:category, tags: [tag, tag2])
      tag2.update!(target_tag: tag)
      expect(category.reload.tags).to include(tag2)
    end
  end

  describe ".topic_count_column" do
    fab!(:admin)

    it "returns 'staff_topic_count' when user is staff" do
      expect(Tag.topic_count_column(Guardian.new(admin))).to eq("staff_topic_count")
    end

    it "returns 'public_topic_count' when user is not staff" do
      expect(Tag.topic_count_column(Guardian.new(user))).to eq("public_topic_count")
    end

    it "returns 'staff_topic_count' when user is not staff but `include_secure_categories_in_tag_counts` site setting is enabled" do
      SiteSetting.include_secure_categories_in_tag_counts = true

      expect(Tag.topic_count_column(Guardian.new(user))).to eq("staff_topic_count")
    end
  end

  describe ".with_localizations" do
    fab!(:tag1) { Fabricate(:tag, name: "strategy", locale: "en") }
    fab!(:tag2) { Fabricate(:tag, name: "design", locale: "en") }

    it "returns tags unchanged when content_localization is disabled" do
      SiteSetting.content_localization_enabled = false
      tags = [tag1, tag2]
      expect(Tag.with_localizations(tags)).to eq(tags)
    end

    it "returns empty input unchanged" do
      SiteSetting.content_localization_enabled = true
      expect(Tag.with_localizations([])).to eq([])
    end

    it "returns Tag AR instances with localizations preloaded" do
      SiteSetting.content_localization_enabled = true
      Fabricate(:tag_localization, tag: tag1, locale: "ja", name: "戦略")

      result = Tag.with_localizations([tag1, tag2])

      expect(result.map(&:id)).to eq([tag1.id, tag2.id])
      expect(result.all? { |t| t.is_a?(Tag) }).to eq(true)
      expect(result.first.localizations).to be_loaded
      expect(result.first.localizations.first.name).to eq("戦略")
    end

    it "preserves order of input tags" do
      SiteSetting.content_localization_enabled = true

      result = Tag.with_localizations([tag2, tag1])

      expect(result.map(&:id)).to eq([tag2.id, tag1.id])
    end
  end

  describe "slug" do
    it "generates slug from name on create" do
      tag = Fabricate(:tag, name: "Hello World")
      expect(tag.slug).to eq("hello-world")
    end

    it "uses empty slug for numeric-only names" do
      tag = Fabricate(:tag, name: "123")
      expect(tag.slug).to eq("")
    end

    it "removes apostrophes from names" do
      tag = Fabricate(:tag, name: "Ruby's Best")
      expect(tag.slug).to eq("rubys-best")
    end

    it "converts special characters to dashes" do
      tag = Fabricate(:tag, name: "hello@world!")
      expect(tag.slug).to eq("hello-world")
    end

    it "handles unicode by converting to dashes" do
      tag = Fabricate(:tag, name: "hello字world")
      expect(tag.slug).to eq("hello-world")
    end

    it "uses empty slug for unicode-only names" do
      tag = Fabricate(:tag, name: "字")
      expect(tag.slug).to eq("")
    end

    it "resolves conflicts by setting slug to empty" do
      tag1 = Fabricate(:tag, name: "test")
      tag2 = Fabricate(:tag, name: "Test!")

      expect(tag1.slug).to eq("test")
      expect(tag2.slug).to eq("")
    end

    it "preserves existing slug when name unchanged" do
      tag = Fabricate(:tag, name: "original")
      original_slug = tag.slug
      tag.update!(description: "new description")
      expect(tag.slug).to eq(original_slug)
    end

    it "regenerates slug when name changes" do
      tag = Fabricate(:tag, name: "original")
      tag.update!(name: "new-name")
      expect(tag.slug).to eq("new-name")
    end

    it "squeezes consecutive dashes and spaces" do
      tag = Fabricate(:tag, name: "hello   world--test")
      expect(tag.slug).to eq("hello-world-test")
    end

    it "trims leading and trailing dashes" do
      tag = Fabricate(:tag, name: "--hello--")
      expect(tag.slug).to eq("hello")
    end
  end

  describe "#slug_for_url" do
    it "returns slug when present" do
      tag = Fabricate(:tag, name: "test")
      expect(tag.slug_for_url).to eq("test")
    end

    it "returns id-tag when slug is empty" do
      Fabricate(:tag, name: "test")
      tag = Fabricate(:tag, name: "Test!")

      expect(tag.slug).to eq("")
      expect(tag.slug_for_url).to eq("#{tag.id}-tag")
    end
  end

  describe "description" do
    it "preserves the raw markdown source and cooks it into a safe description_cooked" do
      tag.description = "Topics about **markdown** and a < b"
      tag.save!

      expect(tag.description).to eq("Topics about **markdown** and a < b")
      expect(tag.description_cooked).to include("<strong>markdown</strong>")
      expect(tag.description_cooked).to include("a &lt; b")
    end

    it "sanitizes unsafe markup when cooking, without mutating the raw source" do
      tag.description =
        "<div>hi</div><script>a=0;</script> <a onclick='const a=0;' href=\"https://www.discourse.org\">discourse</a>"
      tag.save!

      expect(tag.description).to include("<script>")
      expect(tag.description_cooked).not_to include("<script>")
      expect(tag.description_cooked).not_to include("onclick")
      expect(tag.description_cooked).to include('href="https://www.discourse.org"')
    end

    it "clears description_cooked when the description is blank" do
      tag.update!(description: "something")
      expect(tag.description_cooked).to be_present

      tag.update!(description: "")
      expect(tag.description_cooked).to be_nil
    end

    it "stamps the baked version on save" do
      tag.update!(description: "**hi**")
      expect(tag.description_cooked_version).to eq(HasCookedTagDescription::BAKED_VERSION)
    end

    describe ".rebake_old" do
      it "reconciles rows with missing or stale cooked HTML and leaves current ones alone" do
        tag.update!(description: "**current**")
        stale = Fabricate(:tag, description: "**stale**")
        stale.update_columns(description_cooked: nil, description_cooked_version: nil)

        expect(Tag.rebake_old(100)).to eq([])

        expect(stale.reload.description_cooked).to include("<strong>stale</strong>")
        expect(stale.description_cooked_version).to eq(HasCookedTagDescription::BAKED_VERSION)
        expect(
          Tag.where(
            "description_cooked_version IS NULL OR description_cooked_version < ?",
            HasCookedTagDescription::BAKED_VERSION,
          ),
        ).to be_empty
      end
    end
  end

  describe "localizations" do
    fab!(:tag)

    it "can have many localizations" do
      localization1 = Fabricate(:tag_localization, tag:, locale: "ja")
      localization2 = Fabricate(:tag_localization, tag:, locale: "es")

      expect(tag.localizations).to contain_exactly(localization1, localization2)
    end

    describe ".get_localization" do
      it "returns localization for exact locale match" do
        localization = Fabricate(:tag_localization, tag:, locale: "ja", name: "テスト")

        expect(tag.get_localization("ja")).to eq(localization)
      end

      it "returns localization for regionless locale fallback" do
        localization = Fabricate(:tag_localization, tag:, locale: "en")

        expect(tag.get_localization("en_US")).to eq(localization)
      end

      it "returns nil when no localization exists" do
        Fabricate(:tag_localization, tag:, locale: "el")

        expect(tag.get_localization("es")).to be_nil
      end
    end
  end

  describe "tag hashtag remapping" do
    it "enqueues a remap job when the name changes" do
      tag = Fabricate(:tag, name: "support")

      expect_enqueued_with(
        job: :remap_hashtag,
        args: {
          remaps: [{ type: "tag", id: tag.id, old_ref: "support" }],
        },
      ) { tag.update!(name: "help") }
    end

    it "does not enqueue a remap job when only the casing changes" do
      SiteSetting.force_lowercase_tags = false
      tag = Fabricate(:tag, name: "Support")

      expect_not_enqueued_with(job: :remap_hashtag) { tag.update!(name: "support") }
    end

    it "does not enqueue a remap job for unrelated changes" do
      tag = Fabricate(:tag, name: "support")

      expect_not_enqueued_with(job: :remap_hashtag) { tag.update!(description: "a description") }
    end
  end
end
