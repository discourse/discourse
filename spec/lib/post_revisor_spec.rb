# frozen_string_literal: true

describe PostRevisor do
  fab!(:topic)
  fab!(:newuser) { Fabricate(:newuser, last_seen_at: Date.today) }
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:moderator)
  let(:post_args) { { user: newuser, topic: topic } }

  describe "TopicChanges" do
    let(:tc) do
      topic.reload
      PostRevisor::TopicChanges.new(topic, topic.user)
    end

    it "provides a guardian" do
      expect(tc.guardian).to be_an_instance_of Guardian
    end

    it "tracks changes properly" do
      expect(tc.diff).to eq({})

      # it remembers changes we tell it to
      tc.record_change("height", "180cm", "170cm")
      expect(tc.diff["height"]).to eq(%w[180cm 170cm])

      # it works with arrays of values
      tc.record_change("colors", nil, %w[red blue])
      expect(tc.diff["colors"]).to eq([nil, %w[red blue]])

      # it does not record changes to the same val
      tc.record_change("wat", "js", "js")
      expect(tc.diff["wat"]).to be_nil

      tc.record_change("tags", %w[a b], %w[a b])
      expect(tc.diff["tags"]).to be_nil
    end
  end

  describe "rendering user" do
    it "updates the persisted rendering user when a human changes the raw" do
      previous_rendering_user = Fabricate(:user)
      editor = Fabricate(:user, refresh_auto_groups: true)
      post = Fabricate(:post, user: admin, wiki: true)

      post.rendering_user_id = previous_rendering_user.id
      post.save!

      expect(
        described_class.new(post).revise!(
          editor,
          { raw: "#{post.raw}\n\nEdited by another human." },
          bypass_bump: true,
        ),
      ).to eq(true)

      expect(post.reload.rendering_user_id).to eq(editor.id)
    end

    it "preserves the existing rendering user for a mechanical system raw rewrite" do
      rendering_user = Fabricate(:user)
      post = Fabricate(:post, user: admin)

      post.rendering_user_id = rendering_user.id
      post.save!

      expect(
        described_class.new(post).revise!(
          Discourse.system_user,
          { raw: "#{post.raw}\n\nMechanically rewritten content." },
          bypass_bump: true,
        ),
      ).to eq(true)

      post.reload

      expect(post.last_editor_id).to eq(Discourse::SYSTEM_USER_ID)
      expect(post.rendering_user_id).to eq(rendering_user.id)
    end

    it "uses an explicit rendering user for an automated raw rewrite" do
      previous_rendering_user = Fabricate(:user)
      rendering_user = Fabricate(:user)
      post = Fabricate(:post, user: admin)

      post.rendering_user_id = previous_rendering_user.id
      post.save!

      expect(
        described_class.new(post).revise!(
          admin,
          { raw: "#{post.raw}\n\nAutomatically rewritten content." },
          rendering_user_id: rendering_user.id,
          bypass_bump: true,
        ),
      ).to eq(true)

      expect(post.reload.rendering_user_id).to eq(rendering_user.id)
    end
  end

  describe "editing category" do
    it "triggers the :post_edited event with topic_changed?" do
      category = Fabricate(:category)
      category.set_permissions(everyone: :full)
      category.save!
      post = create_post
      events = DiscourseEvent.track_events { post.revise(post.user, category_id: category.id) }

      event = events.find { |e| e[:event_name] == :post_edited }

      expect(event[:params].first).to eq(post)
      expect(event[:params].second).to eq(true)
      expect(event[:params].third).to be_kind_of(PostRevisor)
      expect(event[:params].third.topic_diff).to eq(
        { "category_id" => [SiteSetting.uncategorized_category_id, category.id] },
      )
    end

    it "does not revise category when no permission to create a topic in category" do
      category = Fabricate(:category)
      category.set_permissions(staff: :full)
      category.save!

      post = create_post
      old_id = post.topic.category_id

      post.revise(post.user, category_id: category.id)

      post.reload
      expect(post.topic.category_id).to eq(old_id)

      category.set_permissions(everyone: :full)
      category.save!

      post.revise(post.user, category_id: category.id)

      post.reload
      expect(post.topic.category_id).to eq(category.id)
    end

    it "does not revise category when the destination category requires topic approval" do
      new_category = Fabricate(:category)
      new_category.require_topic_approval = true
      new_category.save!

      post = create_post
      old_category_id = post.topic.category_id

      post.revise(post.user, category_id: new_category.id)
      expect(post.reload.topic.category_id).to eq(old_category_id)

      new_category.require_topic_approval = false
      new_category.save!

      post.revise(post.user, category_id: new_category.id)
      expect(post.reload.topic.category_id).to eq(new_category.id)
    end

    it "does not revise category if incorrect amount of tags" do
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

      new_category = Fabricate(:category, minimum_required_tags: 1)

      post = create_post
      old_category_id = post.topic.category_id

      post.revise(post.user, category_id: new_category.id)
      expect(post.reload.topic.category_id).to eq(old_category_id)

      tag = Fabricate(:tag)
      topic_tag = Fabricate(:topic_tag, topic: post.topic, tag: tag)
      post.revise(post.user, category_id: new_category.id)
      expect(post.reload.topic.category_id).to eq(new_category.id)
      topic_tag.destroy

      post.revise(post.user, category_id: new_category.id, tags: ["test_tag"])
      expect(post.reload.topic.category_id).to eq(new_category.id)
    end

    it "counts a mandatory parent towards the new category's required tag group" do
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      parent = Fabricate(:tag)
      child = Fabricate(:tag, name: "child")
      Fabricate(:tag_group, tags: [child], parent_tag_id: parent.id)
      required_group = Fabricate(:tag_group, tags: [parent])
      category =
        Fabricate(
          :category,
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: required_group, min_count: 1),
          ],
        )
      post = create_post

      expect(post.revise(post.user, category_id: category.id, tags: [child.name.upcase])).to eq(
        true,
      )
      expect(post.reload.topic.category).to eq(category)
      expect(post.topic.tags).to contain_exactly(child, parent)
    end

    it "only counts a new mandatory parent when the editor resubmits the child and can tag" do
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      child = Fabricate(:tag)
      parent = Fabricate(:tag)
      post = create_post(tags: [child.name])
      group = Fabricate(:tag_group, tags: [child], parent_tag_id: parent.id)
      category =
        Fabricate(
          :category,
          allowed_tag_groups: [group.name],
          allow_global_tags: false,
          minimum_required_tags: 2,
        )

      expect(post.revise(post.user, category_id: category.id)).to eq(false)
      expect(post.reload.topic.category).not_to eq(category)

      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:staff]
      changes = { category_id: category.id, tags: [child.name] }
      expect(post.revise(post.user, changes)).to eq(false)
      expect(post.reload.topic.category).not_to eq(category)
      expect(post.topic.tags).to contain_exactly(child)

      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      expect(post.revise(post.user, changes)).to eq(true)
      expect(post.reload.topic.category).to eq(category)
      expect(post.topic.tags).to contain_exactly(child, parent)
    end

    it "skips the tag change event when the resolved tags are already on the topic" do
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      child = Fabricate(:tag)
      parent = Fabricate(:tag)
      Fabricate(:tag_group, tags: [child], parent_tag_id: parent.id)
      post = create_post(tags: [child.name])
      category = Fabricate(:category, minimum_required_tags: 2)

      events =
        DiscourseEvent.track_events(:topic_tags_changed) do
          post.revise(post.user, category_id: category.id, tags: [child.name])
        end

      expect(post.reload.topic.category).to eq(category)
      expect(post.topic.tags).to contain_exactly(child, parent)
      expect(events).to be_empty
    end

    it "allows category change with localized tags" do
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

      tag = Fabricate(:tag)
      tag_group = Fabricate(:tag_group, tags: [tag])
      old_category = Fabricate(:category)
      new_category = Fabricate(:category, tag_groups: [tag_group])

      post = create_post(category: old_category)

      post.revise(post.user, category_id: new_category.id, tags: [{ id: tag.id, name: tag.name }])
      expect(post.reload.topic.category_id).to eq(new_category.id)
    end

    it "allows category change when clearing all tags with an empty array" do
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

      tag = Fabricate(:tag)
      old_category = Fabricate(:category)
      new_category = Fabricate(:category)

      post = create_post(category: old_category, tags: [tag.name])
      expect(post.topic.tags).to contain_exactly(tag)

      post.revise(post.user, category_id: new_category.id, tags: [])
      expect(post.reload.topic.category_id).to eq(new_category.id)
      expect(post.topic.tags).to be_empty
    end

    it "returns an error if the topic does not have minimum amount of tags that the new category requires" do
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

      old_category = Fabricate(:category, minimum_required_tags: 0)
      new_category = Fabricate(:category, minimum_required_tags: 1)

      post = create_post(category: old_category)
      topic = post.topic

      post.revise(post.user, category_id: new_category.id)
      expect(topic.errors.full_messages).to eq([I18n.t("tags.minimum_required_tags", count: 1)])
    end

    it "returns an error if the topic has tags not allowed in the new category" do
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      tag_group = Fabricate(:tag_group, tags: [tag1])
      tag_group2 = Fabricate(:tag_group, tags: [tag2])

      old_category = Fabricate(:category, tag_groups: [tag_group])
      new_category = Fabricate(:category, tag_groups: [tag_group2])

      post = create_post(category: old_category, tags: [tag1.name])
      topic = post.topic

      post.revise(post.user, category_id: new_category.id)
      expect(topic.errors.full_messages).to eq(
        [
          I18n.t(
            "tags.forbidden.restricted_tags_cannot_be_used_in_category",
            count: 1,
            tags: tag1.name,
            category: new_category.name,
          ),
        ],
      )
    end

    it "returns an error if the topic is missing tags required from a tag group in the new category" do
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

      tag1 = Fabricate(:tag)
      tag_group = Fabricate(:tag_group, tags: [tag1])

      old_category = Fabricate(:category)
      new_category =
        Fabricate(
          :category,
          category_required_tag_groups: [
            CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
          ],
        )

      post = create_post(category: old_category)
      topic = post.topic

      post.revise(post.user, category_id: new_category.id)
      expect(topic.errors.full_messages).to eq(
        [
          I18n.t(
            "tags.required_tags_from_group",
            count: 1,
            tag_group_name: tag_group.name,
            tags: tag1.name,
          ),
        ],
      )
    end
  end

  describe "editing tags" do
    subject(:post_revisor) { PostRevisor.new(post) }

    fab!(:post)

    before do
      Jobs.run_immediately!

      TopicUser.change(
        newuser.id,
        post.topic_id,
        notification_level: TopicUser.notification_levels[:watching],
      )
    end

    it "creates notifications" do
      expect { post_revisor.revise!(admin, tags: ["new-tag"]) }.to change { Notification.count }.by(
        1,
      )
    end

    it "skips notifications if disable_tags_edit_notifications" do
      SiteSetting.disable_tags_edit_notifications = true

      expect { post_revisor.revise!(admin, tags: ["new-tag"]) }.not_to change { Notification.count }
    end

    it "doesn't create a small_action post when create_post_for_category_and_tag_changes is false" do
      SiteSetting.create_post_for_category_and_tag_changes = false

      expect { post_revisor.revise!(admin, tags: ["new-tag"]) }.not_to change { Post.count }
    end

    it "edits a topic's tags" do
      tag = Fabricate(:tag)
      post_revisor.revise!(admin, tags: [{ id: tag.id, name: "outdated" }])
      expect(post.topic.reload.tags).to contain_exactly(tag)

      post_revisor.revise!(admin, tags: ["a-whole-new-tag"])
      expect(post.topic.reload.tags).to match_array([have_attributes(name: "a-whole-new-tag")])
    end

    it "does not create an empty revision when only synonyms of existing tags are submitted" do
      canonical = Fabricate(:tag, name: "apple-inc")
      aapl = Fabricate(:tag, name: "aapl", target_tag: canonical)
      appl = Fabricate(:tag, name: "appl", target_tag: canonical)
      post.topic.tags << canonical

      expect do
        post_revisor.revise!(
          admin,
          tags: [
            { id: aapl.id, name: "aapl" },
            { id: appl.id, name: "appl" },
            { id: canonical.id, name: "apple-inc" },
          ],
        )
      end.not_to change { PostRevision.count }
      expect(post.topic.reload.tags).to contain_exactly(canonical)
    end

    it "does not create an empty revision when synonym names are submitted as strings" do
      canonical = Fabricate(:tag, name: "tesla-inc")
      Fabricate(:tag, name: "tsla", target_tag: canonical)
      post.topic.tags << canonical

      expect do post_revisor.revise!(admin, tags: %w[tsla tesla-inc]) end.not_to change {
        PostRevision.count
      }
      expect(post.topic.reload.tags).to contain_exactly(canonical)
    end

    describe "when `create_post_for_category_and_tag_changes` site setting is enabled" do
      fab!(:tag1) { Fabricate(:tag, name: "first-tag") }
      fab!(:tag2) { Fabricate(:tag, name: "second-tag") }

      before do
        SiteSetting.create_post_for_category_and_tag_changes = true
        SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff]
      end

      it "keeps only names visible to configured whisper readers and staff email readers" do
        helpers = Fabricate(:group)
        helper_tag = Fabricate(:tag)
        staff_tag = Fabricate(:tag)
        Fabricate(:tag_group, tags: [helper_tag], permissions: { helpers.name => 1 })
        Fabricate(:tag_group, tags: [staff_tag], permissions: { "staff" => 1 })
        private_category = Fabricate(:private_category, group: helpers)
        public_category = Fabricate(:category)
        post.topic.update!(category: private_category)
        SiteSetting.whispers_allowed_groups = helpers.id.to_s

        post_revisor.revise!(
          admin,
          tags: [helper_tag.name, staff_tag.name, tag1.name],
          category_id: public_category.id,
        )

        expect(post.topic.reload.tags).to contain_exactly(helper_tag, staff_tag, tag1)
        expect(post.topic.category).to eq(public_category)
        tag_whisper = post.topic.posts.find_by!(action_code: "tags_changed")
        expect(tag_whisper.raw).to eq(I18n.t("topic_tag_changed.added", added: "##{tag1.name}"))
        expect(Array(tag_whisper.custom_fields["tags_added"])).to eq([tag1.name])
        expect(post.topic.posts.find_by!(action_code: "category_changed").raw).to eq(
          I18n.t("topic_category_changed_to", to: "##{public_category.slug_ref}"),
        )
      end

      it "does not create change whispers when no changed names are visible to every reader" do
        helpers = Fabricate(:group)
        hidden_tag = Fabricate(:tag)
        Fabricate(:tag_group, tags: [hidden_tag], permissions: { helpers.name => 1 })
        old_category = Fabricate(:private_category, group: helpers)
        new_category = Fabricate(:private_category, group: helpers)
        post.topic.update!(category: old_category)
        SiteSetting.whispers_allowed_groups = helpers.id.to_s

        post_revisor.revise!(admin, tags: [hidden_tag.name], category_id: new_category.id)

        expect(post.topic.reload.tags).to contain_exactly(hidden_tag)
        expect(post.topic.category).to eq(new_category)
        expect(post.topic.posts.where(action_code: %w[tags_changed category_changed])).not_to exist
      end

      it "Creates a small_action post with correct translation when both adding and removing tags" do
        post.topic.update!(tags: [tag1])

        expect { post_revisor.revise!(admin, tags: [tag2.name]) }.to change {
          Post.where(topic_id: post.topic_id, action_code: "tags_changed").count
        }.by(1)

        expect(post.topic.ordered_posts.last.raw).to eq(
          I18n.t(
            "topic_tag_changed.added_and_removed",
            added: "##{tag2.name}",
            removed: "##{tag1.name}",
          ),
        )
      end

      it "Creates a small_action post with correct translation when adding tags" do
        post.topic.update!(tags: [])

        expect { post_revisor.revise!(admin, tags: [tag1.name]) }.to change {
          Post.where(topic_id: post.topic_id, action_code: "tags_changed").count
        }.by(1)

        expect(post.topic.ordered_posts.last.raw).to eq(
          I18n.t("topic_tag_changed.added", added: "##{tag1.name}"),
        )
      end

      it "Creates a small_action post with correct translation when removing tags" do
        tag1.update!(name: "first-İstanbul-猫")
        post.topic.update!(tags: [tag1, tag2])

        expect { post_revisor.revise!(admin, tags: []) }.to change {
          Post.where(topic_id: post.topic_id, action_code: "tags_changed").count
        }.by(1)

        expect(post.topic.ordered_posts.last.raw).to eq(
          I18n.t("topic_tag_changed.removed", removed: "##{tag1.name}, ##{tag2.name}"),
        )
      end

      it "keeps tag references from exposing a private category with the same slug" do
        SiteSetting.suppress_secured_categories_from_admin = true
        group = Fabricate(:group)
        admin.groups << group
        category = Fabricate(:private_category, group:, slug: tag1.name)
        post.topic.update!(tags: [])

        post_revisor.revise!(admin, tags: [tag1.name])

        whisper = post.topic.ordered_posts.last
        expect(whisper.raw).to eq(I18n.t("topic_tag_changed.added", added: "##{tag1.name}::tag"))
        expect(whisper.cooked).to include('data-type="tag"')
        expect(whisper.cooked).not_to include(category.name)
      end

      it "does not cook a private category through Markdown emphasis between tag names" do
        SiteSetting.suppress_secured_categories_from_admin = true
        group = Fabricate(:group)
        admin.groups << group
        category = Fabricate(:private_category, group:, slug: "secret-project")
        tags = [Fabricate(:tag, name: "_a"), Fabricate(:tag, name: "secret-project_")]
        post.topic.update!(tags: [])
        expect(PrettyText.cook("#secret-project", user_id: admin.id)).to include(category.name)

        post_revisor.revise!(admin, tags: tags.map(&:name))

        whisper = post.topic.posts.find_by!(action_code: "tags_changed")
        expect(whisper.cooked).not_to include(category.name)
      end

      it "does not cook a private category from legacy tag markup" do
        SiteSetting.suppress_secured_categories_from_admin = true
        group = Fabricate(:group)
        admin.groups << group
        category = Fabricate(:private_category, group:, slug: "collision")
        names = ["#collision", "&num;collision", "`#collision", "first tag"]
        names.each { |name| Fabricate(:tag, name:) }
        post.topic.update!(tags: [])
        expect(PrettyText.cook("&num;collision", user_id: admin.id)).to include(category.name)

        post_revisor.revise!(admin, tags: names)

        whisper = post.topic.posts.find_by!(action_code: "tags_changed")
        expect(whisper.raw).to include(
          "` #collision `",
          "` &num;collision `",
          "`` `#collision ``",
          "first tag",
        )
        expect(whisper.cooked).not_to include(category.name)
      end

      it "keeps category names when staff have access through their role groups" do
        current_category = Fabricate(:category, permissions: { admins: :full, moderators: :full })
        category = Fabricate(:category, permissions: { admins: :full, moderators: :full })
        post.topic.update!(category: current_category)

        expect { post_revisor.revise!(admin, category_id: category.id) }.to change {
          Post.where(topic_id: post.topic_id, action_code: "category_changed").count
        }.by(1)

        expect(post.topic.ordered_posts.last.raw).to eq(
          I18n.t(
            "topic_category_changed",
            to: "##{category.slug}",
            from: "##{current_category.slug}",
          ),
        )
      end

      it "Creates a small_action as a whisper when category is changed" do
        category = Fabricate(:category)

        expect { post_revisor.revise!(admin, category_id: category.id) }.to change {
          Post.where(topic_id: post.topic_id, action_code: "category_changed").count
        }.by(1)

        expect(post.topic.ordered_posts.last.post_type).to eq(Post.types[:whisper])
      end

      it "does not create a small_action or notification when a restricted tag is rejected" do
        allowed_tag = Fabricate(:tag, name: "allowed-tag")

        post.topic.update!(tags: [allowed_tag])

        category = post.topic.category
        category.update!(allow_global_tags: false)
        category.tags = [allowed_tag]
        category.save!

        expect do
          post_revisor.revise!(admin, tags: [allowed_tag.name, "disallowed-tag"])
        end.not_to change { Post.where(topic_id: post.topic_id, action_code: "tags_changed").count }

        expect(post.topic.reload.tags.pluck(:name)).to contain_exactly(allowed_tag.name)
        expect(Jobs::NotifyTagChange.jobs.size).to eq(0)
      end

      describe "with PMs" do
        fab!(:pm, :private_message_topic)
        let(:first_post) { create_post(user: admin, topic: pm, allow_uncategorized_topics: false) }

        it "does not name tags that whisper readers cannot see on the PM" do
          SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:admins]
          pm.topic_allowed_users.create!(user: moderator)

          PostRevisor.new(first_post).revise!(admin, tags: [tag1.name])

          expect(pm.reload.tags).to contain_exactly(tag1)
          expect(pm.posts.where(action_code: "tags_changed")).not_to exist

          SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:staff]
          PostRevisor.new(first_post).revise!(admin, tags: [tag1.name, tag2.name])

          expect(pm.posts.find_by!(action_code: "tags_changed").raw).to eq(
            I18n.t("topic_tag_changed.added", added: "##{tag2.name}"),
          )
        end

        fab!(:category) { Fabricate(:category, topic_count: 1) }
        it "Does not create a category change small_action post when converting to a topic" do
          expect do
            TopicConverter.new(first_post.topic, admin).convert_to_public_topic(category.id)
          end.to change { category.reload.topic_count }.by(1)
        end
      end
    end
  end

  describe "editing locale" do
    it "updates the post's locale" do
      post = Fabricate(:post)

      PostRevisor.new(post).revise!(post.user, locale: "ja")

      post.reload
      expect(post.locale).to eq("ja")
    end

    it "destroys localizations in the new language when the editor can localize the post" do
      SiteSetting.content_localization_enabled = true
      post = Fabricate(:post, locale: "en")
      Fabricate(:post_localization, post:, locale: "ja")
      es_localization = Fabricate(:post_localization, post:, locale: "es")

      PostRevisor.new(post).revise!(Fabricate(:admin), locale: "ja")

      expect(post.localizations.reload).to contain_exactly(es_localization)
    end

    it "keeps localizations when the editor cannot localize the post" do
      SiteSetting.content_localization_enabled = true
      post = Fabricate(:post, locale: "en", wiki: true)
      ja_localization = Fabricate(:post_localization, post:, locale: "ja")

      PostRevisor.new(post).revise!(Fabricate(:user, trust_level: TrustLevel[1]), locale: "ja")

      expect(post.reload.locale).to eq("ja")
      expect(post.localizations.reload).to contain_exactly(ja_localization)
    end

    it "keeps the topic locale unchanged when editing the first post locale" do
      post = Fabricate(:post, locale: "en")
      post.topic.update!(locale: "fr")

      PostRevisor.new(post).revise!(post.user, locale: "ja")

      expect(post.topic.reload.locale).to eq("fr")
    end
  end

  describe "revise wiki" do
    before { SiteSetting.unique_posts_mins = 10 }

    it "allows the user to change it to a wiki" do
      pc =
        PostCreator.new(newuser, topic_id: topic.id, raw: "this is a post that will become a wiki")
      post = pc.create
      expect(post.revise(post.user, wiki: true)).to be_truthy
      post.reload
      expect(post.wiki).to be_truthy
    end
  end

  context "when the review_every_post setting is enabled" do
    let(:post) { Fabricate(:post, post_args) }
    let(:revisor) { PostRevisor.new(post) }

    before { SiteSetting.review_every_post = true }

    it "queues the post when a regular user edits it" do
      expect {
        revisor.revise!(
          post.user,
          { raw: "updated body" },
          revised_at: post.updated_at + 10.minutes,
        )
      }.to change(ReviewablePost, :count).by(1)
    end

    it "does nothing when a staff member edits a post" do
      admin = Fabricate(:admin)

      expect { revisor.revise!(admin, { raw: "updated body" }) }.not_to change(
        ReviewablePost,
        :count,
      )
    end

    it "skips grace period edits" do
      SiteSetting.editing_grace_period = 1.minute

      expect {
        revisor.revise!(
          post.user,
          { raw: "updated body" },
          revised_at: post.updated_at + 10.seconds,
        )
      }.not_to change(ReviewablePost, :count)
    end
  end

  describe "topic bumping" do
    subject(:post_revisor) { PostRevisor.new(post) }

    let(:post) { Fabricate(:post, post_args) }

    it "doesn't bump the topic when editing the last post" do
      expect {
        post_revisor.revise!(
          post.user,
          { raw: "updated body" },
          revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
        )
      }.not_to change { post.topic.bumped_at }
    end

    it "doesn't bump the topic when editing a post that isn't the last post" do
      create_post(topic_id: post.topic.id)
      expect {
        post_revisor.revise!(
          post.user,
          { raw: "updated body" },
          revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
        )
      }.not_to change { post.topic.bumped_at }
    end

    it "doesn't bump the topic when editing the topic title" do
      expect {
        post_revisor.revise!(
          post.user,
          { title: "This is an updated topic title" },
          revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
        )
      }.not_to change { post.topic.bumped_at }
    end

    it "doesn't bump the topic when editing the topic category" do
      expect {
        post_revisor.revise!(
          post.user,
          { category_id: Fabricate(:category).id },
          revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
        )
      }.not_to change { post.topic.bumped_at }
    end

    it "doesn't bump the topic when editing tags" do
      expect { post_revisor.revise!(post.user, { tags: %w[totally update] }) }.not_to change {
        post.topic.bumped_at
      }
    end

    describe "should_bump_topic plugin modifier" do
      let(:plugin_instance) { Plugin::Instance.new }
      let(:modifier_return_value) { nil }
      let(:modifier_block) do
        Proc.new do |value, modifier_post, modifier_post_changes, modifier_topic_changes, editor|
          modifier_return_value
        end
      end

      before { plugin_instance.register_modifier(:should_bump_topic, &modifier_block) }

      after do
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :should_bump_topic,
          &modifier_block
        )
      end

      context "when the modifier returns false" do
        let(:modifier_return_value) { false }

        it "prevents bumping" do
          expect {
            post_revisor.revise!(
              post.user,
              { raw: "updated body" },
              revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
            )
          }.not_to change { post.topic.bumped_at }
        end
      end

      context "when the modifier returns true" do
        let(:modifier_return_value) { true }

        it "bumps the topic" do
          expect {
            post_revisor.revise!(
              post.user,
              { raw: "updated body" },
              revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
            )
          }.to change { post.topic.reload.bumped_at }
        end

        it "bumps the persisted topic when editing raw and title" do
          post.topic.update!(bumped_at: 1.day.ago)

          expect {
            post_revisor.revise!(
              post.user,
              { raw: "updated body", title: "This is an updated topic title" },
              revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
            )
          }.to change { post.topic.reload.bumped_at }
        end

        it "keeps post changes available to the modifier before advancing the draft" do
          DiscoursePluginRegistry.unregister_modifier(
            plugin_instance,
            :should_bump_topic,
            &modifier_block
          )

          inspecting_modifier =
            Proc.new do |value, modifier_post, modifier_post_changes, modifier_topic_changes, editor|
              modifier_post.is_first_post? && modifier_post_changes.any?
            end

          plugin_instance.register_modifier(:should_bump_topic, &inspecting_modifier)

          expect {
            post_revisor.revise!(
              post.user,
              { raw: "updated body", title: "Updated topic title" },
              revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
            )
          }.to change { post.topic.reload.bumped_at }
        ensure
          if defined?(inspecting_modifier)
            DiscoursePluginRegistry.unregister_modifier(
              plugin_instance,
              :should_bump_topic,
              &inspecting_modifier
            )
          end
          plugin_instance.register_modifier(:should_bump_topic, &modifier_block)
        end

        it "doesn't bump the topic when the title edit is invalid" do
          original_raw = post.raw
          post.topic.update!(bumped_at: 1.day.ago)

          messages =
            MessageBus.track_publish(TopicTrackingState::LATEST_MESSAGE_BUS_CHANNEL) do
              expect {
                result =
                  post_revisor.revise!(
                    post.user,
                    { raw: "updated body", title: "New Title" },
                    revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
                  )
                expect(result).to eq(false)
              }.not_to change { post.topic.reload.bumped_at }
            end

          expect(messages).to be_empty
          expect(post.reload.raw).to eq(original_raw)
          expect(post.version).to eq(1)
        end
      end
    end

    context "for a wiki topic" do
      before { post.update!(wiki: true) }

      it "bumps the topic when the OP is edited" do
        expect {
          post_revisor.revise!(
            post.user,
            { raw: "updated body" },
            revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
          )
        }.to change { post.topic.bumped_at }
      end

      it "doesn't bump the topic when another post is edited" do
        other_post = Fabricate(:post, topic: topic)
        post_revisor_other = PostRevisor.new(other_post)

        expect {
          post_revisor_other.revise!(
            post.user,
            { raw: "updated body" },
            revised_at: post.updated_at + SiteSetting.editing_grace_period + 1.second,
          )
        }.not_to change { post.topic.bumped_at }
      end
    end

    context "with hidden tags" do
      let(:bumped_at) { 1.day.ago }

      before do
        post.topic.update!(bumped_at: bumped_at)
        create_hidden_tags(%w[important secret])
        post.topic.tags = [
          Fabricate(:tag, name: "super"),
          Tag.where(name: "important").first,
          Fabricate(:tag, name: "stuff"),
        ]
      end

      it "doesn't bump topic if only staff-only tags are added" do
        expect {
          result =
            post_revisor.revise!(
              Fabricate(:admin),
              raw: post.raw,
              tags: post.topic.tags.map(&:name) + ["secret"],
            )
          expect(result).to eq(true)
        }.to_not change { post.topic.reload.bumped_at }
      end

      it "doesn't bump topic if only staff-only tags are removed" do
        expect {
          result =
            post_revisor.revise!(
              Fabricate(:admin),
              raw: post.raw,
              tags: post.topic.tags.map(&:name) - %w[important secret],
            )
          expect(result).to eq(true)
        }.to_not change { post.topic.reload.bumped_at }
      end

      it "doesn't bump topic if only staff-only tags are removed and there are no tags left" do
        post.topic.tags = Tag.where(name: %w[important secret]).to_a
        expect {
          result = post_revisor.revise!(Fabricate(:admin), raw: post.raw, tags: [])
          expect(result).to eq(true)
        }.to_not change { post.topic.reload.bumped_at }
      end

      it "doesn't bump topic if empty string is given" do
        post.topic.tags = Tag.where(name: %w[important secret]).to_a
        expect {
          result = post_revisor.revise!(Fabricate(:admin), raw: post.raw, tags: [""])
          expect(result).to eq(true)
        }.to_not change { post.topic.reload.bumped_at }
      end

      it "doesn't bump topic if non staff-only tags are added" do
        expect {
          result =
            post_revisor.revise!(
              Fabricate(:admin),
              raw: post.raw,
              tags: post.topic.tags.map(&:name) + [Fabricate(:tag).name],
            )
          expect(result).to eq(true)
        }.not_to change { post.topic.reload.bumped_at }
      end
    end
  end

  describe "draft cleanup" do
    fab!(:post)

    it "deletes the draft after successful revision" do
      draft_key = post.topic.draft_key
      Draft.set(post.user, draft_key, 0, '{"reply":"test draft"}')

      expect(Draft.find_by(user_id: post.user.id, draft_key: draft_key)).to be_present

      post.revise(post.user, raw: "updated content here for the test")

      expect(Draft.find_by(user_id: post.user.id, draft_key: draft_key)).to be_nil
    end

    it "deletes the draft even when draft sequence exceeds DraftSequence" do
      draft_key = post.topic.draft_key

      # Simulate edge case: draft sequence is higher than DraftSequence
      # When DraftSequence.next! runs, it increments to 6, but sequence < 6 doesn't catch sequence 6
      Draft.create!(user: post.user, draft_key: draft_key, data: '{"reply":"test"}', sequence: 6)
      DraftSequence.create!(user_id: post.user.id, draft_key: draft_key, sequence: 5)

      expect(Draft.find_by(user_id: post.user.id, draft_key: draft_key)).to be_present

      post.revise(post.user, raw: "updated content here for the test")

      expect(Draft.find_by(user_id: post.user.id, draft_key: draft_key)).to be_nil
    end
  end

  describe "revising reply_to_post_number" do
    fab!(:topic)
    fab!(:op_author, :user)
    fab!(:first_reply_author, :user)
    fab!(:second_reply_author, :user)
    fab!(:editor) { Fabricate(:user, refresh_auto_groups: true) }

    fab!(:original_post) { Fabricate(:post, topic: topic, user: op_author, post_number: 1) }
    fab!(:first_reply) do
      PostCreator.create!(
        first_reply_author,
        topic_id: topic.id,
        raw: "first reply body, long enough to be valid",
        reply_to_post_number: 1,
      )
    end
    fab!(:second_reply) do
      PostCreator.create!(
        second_reply_author,
        topic_id: topic.id,
        raw: "second reply body, long enough to be valid",
        reply_to_post_number: 1,
      )
    end
    fab!(:post_to_edit) do
      PostCreator.create!(
        editor,
        topic_id: topic.id,
        raw: "my reply body, long enough to be valid",
        reply_to_post_number: 1,
      )
    end

    def revise(value, opts = {})
      PostRevisor.new(post_to_edit).revise!(
        editor,
        { reply_to_post_number: value },
        { bypass_rate_limiter: true }.merge(opts),
      )
    end

    it "reparents to another earlier post and syncs reply_to_user_id" do
      original_parent_reply_count = original_post.reload.reply_count

      expect(revise(first_reply.post_number)).to eq(true)

      post_to_edit.reload
      expect(post_to_edit.reply_to_post_number).to eq(first_reply.post_number)
      expect(post_to_edit.reply_to_user_id).to eq(first_reply.user_id)
      expect(first_reply.reload.reply_count).to eq(1)
      expect(original_post.reload.reply_count).to eq(original_parent_reply_count - 1)
    end

    it "removes the reply relationship when set to nil" do
      expect(revise(nil)).to eq(true)

      post_to_edit.reload
      expect(post_to_edit.reply_to_post_number).to be_nil
      expect(post_to_edit.reply_to_user_id).to be_nil
      expect(PostReply.where(post_id: original_post.id, reply_post_id: post_to_edit.id)).to be_empty
    end

    it "tracks the change in a PostRevision" do
      revise(first_reply.post_number, force_new_version: true)

      revision = post_to_edit.post_revisions.order(:number).last
      expect(revision.modifications["reply_to_post_number"]).to eq([1, first_reply.post_number])
    end

    it "does not create a revision when the value is unchanged" do
      expect { revise(post_to_edit.reply_to_post_number) }.not_to change {
        post_to_edit.post_revisions.count
      }
    end

    it "rejects a self-reference" do
      expect(revise(post_to_edit.post_number)).to eq(false)
      expect(post_to_edit.errors[:reply_to_post_number]).to be_present
      expect(post_to_edit.reload.reply_to_post_number).to eq(1)
    end

    it "rejects a later post in the topic" do
      later_post =
        PostCreator.create!(
          first_reply_author,
          topic_id: topic.id,
          raw: "a later post, long enough to be valid",
        )
      expect(revise(later_post.post_number)).to eq(false)
      expect(post_to_edit.errors[:reply_to_post_number]).to be_present
    end

    it "rejects a post that does not exist in the topic" do
      expect(revise(999)).to eq(false)
      expect(post_to_edit.errors[:reply_to_post_number]).to be_present
    end

    it "rejects a deleted post" do
      first_reply.trash!
      expect(revise(first_reply.post_number)).to eq(false)
      expect(post_to_edit.errors[:reply_to_post_number]).to be_present
    end

    it "keeps the PostReply row for the old parent if the post still quotes it" do
      post_to_edit.update!(
        raw: "quoting\n[quote=\"#{op_author.username}, post:1, topic:#{topic.id}\"]hi[/quote]",
      )
      post_to_edit.extract_quoted_post_numbers
      post_to_edit.save!

      expect(revise(first_reply.post_number)).to eq(true)
      expect(
        PostReply.where(post_id: original_post.id, reply_post_id: post_to_edit.id),
      ).to be_present
    end

    it "rejects a target the editor cannot see" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff]
      whisper =
        PostCreator.create!(
          admin,
          topic_id: topic.id,
          raw: "a whisper the editor cannot see",
          post_type: Post.types[:whisper],
        )

      expect(revise(whisper.post_number)).to eq(false)
      expect(post_to_edit.errors[:reply_to_post_number]).to be_present
    end

    it "does not create new PostReply rows when the post save fails" do
      SiteSetting.min_post_length = 500
      new_parent_reply_count = first_reply.reload.reply_count

      result =
        PostRevisor.new(post_to_edit).revise!(
          editor,
          { raw: "too short", reply_to_post_number: first_reply.post_number },
          bypass_rate_limiter: true,
        )

      expect(result).to eq(false)
      expect(PostReply.where(post_id: first_reply.id, reply_post_id: post_to_edit.id)).to be_empty
      expect(first_reply.reload.reply_count).to eq(new_parent_reply_count)
    end

    it "cleans up the PostReply row when the previous parent is already trashed" do
      original_post.trash!

      expect(
        PostReply.where(post_id: original_post.id, reply_post_id: post_to_edit.id),
      ).to be_present

      expect(revise(first_reply.post_number)).to eq(true)

      expect(PostReply.where(post_id: original_post.id, reply_post_id: post_to_edit.id)).to be_empty
    end

    context "with nested reply stats" do
      def direct_reply_count(post)
        NestedViewPostStat.where(post_id: post.id).pick(:direct_reply_count) || 0
      end

      def total_descendant_count(post)
        NestedViewPostStat.where(post_id: post.id).pick(:total_descendant_count) || 0
      end

      it "moves the subtree between ancestor chains on reparent" do
        SiteSetting.nested_replies_enabled = true

        nested_op = Fabricate(:post, topic: topic, user: op_author)
        nested_reparent_target =
          PostCreator.create!(
            first_reply_author,
            topic_id: topic.id,
            raw: "reparent target, long enough to be valid",
            reply_to_post_number: nested_op.post_number,
          )
        moved_post =
          PostCreator.create!(
            editor,
            topic_id: topic.id,
            raw: "the one we'll reparent, long enough",
            reply_to_post_number: nested_op.post_number,
          )

        # Before: nested_op has two direct children (target + moved_post).
        expect(direct_reply_count(nested_op)).to eq(2)
        expect(total_descendant_count(nested_op)).to eq(2)
        expect(direct_reply_count(nested_reparent_target)).to eq(0)
        expect(total_descendant_count(nested_reparent_target)).to eq(0)

        result =
          PostRevisor.new(moved_post).revise!(
            editor,
            { reply_to_post_number: nested_reparent_target.post_number },
            bypass_rate_limiter: true,
          )

        expect(result).to eq(true)
        # After: moved_post now lives under target. nested_op stays a shared
        # ancestor (2 total descendants) but loses a direct child; target
        # gains one direct + one total.
        expect(direct_reply_count(nested_op)).to eq(1)
        expect(total_descendant_count(nested_op)).to eq(2)
        expect(direct_reply_count(nested_reparent_target)).to eq(1)
        expect(total_descendant_count(nested_reparent_target)).to eq(1)
      end

      it "moves the subtree up when the new target is the current grandparent" do
        SiteSetting.nested_replies_enabled = true

        nested_op = Fabricate(:post, topic: topic, user: op_author)
        middle =
          PostCreator.create!(
            first_reply_author,
            topic_id: topic.id,
            raw: "middle, long enough to be valid",
            reply_to_post_number: nested_op.post_number,
          )
        moved_post =
          PostCreator.create!(
            editor,
            topic_id: topic.id,
            raw: "will move up, long enough",
            reply_to_post_number: middle.post_number,
          )

        expect(direct_reply_count(nested_op)).to eq(1)
        expect(total_descendant_count(nested_op)).to eq(2)
        expect(direct_reply_count(middle)).to eq(1)
        expect(total_descendant_count(middle)).to eq(1)

        PostRevisor.new(moved_post).revise!(
          editor,
          { reply_to_post_number: nested_op.post_number },
          bypass_rate_limiter: true,
        )

        # middle loses its only descendant; nested_op's total stays at 2,
        # its direct child count goes from 1 to 2.
        expect(direct_reply_count(middle)).to eq(0)
        expect(total_descendant_count(middle)).to eq(0)
        expect(direct_reply_count(nested_op)).to eq(2)
        expect(total_descendant_count(nested_op)).to eq(2)
      end
    end
  end
end
