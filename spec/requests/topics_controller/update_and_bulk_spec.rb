# coding: utf-8
# frozen_string_literal: true

RSpec.describe TopicsController do
  fab!(:topic)
  fab!(:dest_topic, :topic)
  fab!(:invisible_topic) { Fabricate(:topic, visible: false) }

  fab!(:pm, :private_message_topic)

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user_2) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author1) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author2, :user)
  fab!(:post_author3, :user)
  fab!(:post_author4, :user)
  fab!(:post_author5, :user)
  fab!(:post_author6, :user)
  fab!(:moderator)
  fab!(:admin)
  fab!(:trust_level_0)
  fab!(:trust_level_1)
  fab!(:trust_level_4)

  fab!(:category)
  fab!(:tracked_category, :category)
  fab!(:shared_drafts_category, :category)
  fab!(:staff_category) do
    Fabricate(:category).tap do |staff_category|
      staff_category.set_permissions(staff: :full)
      staff_category.save!
    end
  end

  fab!(:group_user) { Fabricate(:group_user, user:) }
  fab!(:tag)

  before { SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

  describe "#update" do
    it "does not update a topic for an anonymous user" do
      put "/t/1.json", params: { slug: "xyz" }
      expect(response.status).to eq(403)
    end

    describe "when logged in" do
      fab!(:topic) { Fabricate(:topic, user: user) }

      fab!(:first_post) { Fabricate(:post, user: post_author1, topic: topic) }

      before do
        SiteSetting.editing_grace_period = 0
        sign_in(user)
      end

      it "can not change category to a disallowed category" do
        category.set_permissions(staff: :full)
        category.save!

        put "/t/#{topic.id}.json", params: { category_id: category.id }

        expect(response.status).to eq(403)
        expect(topic.reload.category_id).not_to eq(category.id)
      end

      it "can not move to a category that requires topic approval" do
        category.require_topic_approval = true
        category.save!

        put "/t/#{topic.id}.json", params: { category_id: category.id }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"].first).to eq(
          I18n.t("category.errors.move_topic_to_category_disallowed"),
        )
        expect(topic.reload.category_id).not_to eq(category.id)
      end

      it "does not let a moderator move a topic to a category they cannot see" do
        private_category =
          Fabricate(:private_category, group: Fabricate(:group), user: post_author1)
        sign_in(moderator)

        put "/t/#{topic.id}.json", params: { category_id: private_category.id }

        expect(response.status).to eq(403)
        expect(topic.reload.category_id).not_to eq(private_category.id)
      end

      context "when updating shared drafts" do
        fab!(:topic) { Fabricate(:topic, category: shared_drafts_category, user: post_author1) }
        fab!(:shared_draft) { Fabricate(:shared_draft, topic: topic, category: tracked_category) }

        it "changes destination category" do
          put "/t/#{topic.id}.json", params: { category_id: category.id }

          expect(response.status).to eq(403)
          expect(topic.shared_draft.category_id).not_to eq(category.id)
        end
      end

      it "rejects unsupported archetypes, non-digit IDs, and invalid title or category parameters" do
        put "/t/#{topic.id}.json", params: { archetype: Archetype.banner }

        topic.reload
        expect(topic.archetype).to eq(Archetype.default)

        put "/t/#{topic.id}.json", params: { archetype: "unknown" }

        expect(response.status).to eq(422)
        expect(topic.reload.archetype).to eq(Archetype.default)

        non_digit_id = "asdf"
        original_title = topic.title
        put "/t/#{non_digit_id}.json", params: { title: "This is a new title for the topic" }

        topic.reload
        expect(topic.title).to eq(original_title)
        expect(response.status).to eq(404)

        put "/t/#{topic.slug}/#{topic.id}.json", params: { title: "asdf" }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to match_array(
          [/Title is too short/, /Title seems unclear/],
        )

        put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: -1 }

        expect(response.status).to eq(422)
      end

      it "does not allow a regular user to convert a private message to a public topic" do
        private_message = Fabricate(:private_message_topic, user: user, recipient: user_2)
        Fabricate(:post, topic: private_message, user: user)
        victim_reply = Fabricate(:post, topic: private_message, user: user_2, raw: "private reply")

        sign_in(post_author2)
        get "/t/#{private_message.slug}/#{private_message.id}.json"
        blocked_status = response.status
        expect(blocked_status).to be_in([403, 404])
        expect(response.body).not_to include(victim_reply.raw)

        sign_in(user)
        put "/t/#{private_message.slug}/#{private_message.id}.json",
            params: {
              archetype: Archetype.default,
              category_id: category.id,
            }
        update_status = response.status
        update_body = response.parsed_body

        sign_in(post_author2)
        get "/t/#{private_message.slug}/#{private_message.id}.json"

        aggregate_failures do
          expect(update_status).to eq(422)
          expect(update_body["errors"]).to include(
            I18n.t("activerecord.errors.models.topic.attributes.base.unable_to_update"),
          )
          expect(private_message.reload).to be_private_message
          expect(private_message.category_id).to be_nil
          expect(response.status).to eq(blocked_status)
          expect(response.body).not_to include(victim_reply.raw)
        end
      end

      it "raises an exception when the user doesn't have permission to update the topic" do
        topic.update!(archived: true)
        put "/t/#{topic.slug}/#{topic.id}.json"

        expect(response.status).to eq(403)
      end

      context "with webhooks" do
        fab!(:post_hook, :post_web_hook)
        fab!(:topic_hook, :topic_web_hook)

        it "updates the title and emits only the topic webhook" do
          SiteSetting.tagging_enabled = true

          put "/t/#{topic.slug}/#{topic.id}.json",
              params: {
                title: "This is a new title for the topic",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["basic_topic"]).to be_present
          expect(response.parsed_body).not_to have_key("tags")
          topic.reload
          expect(topic.title).to eq("This is a new title for the topic")

          # emits a topic_edited event but not a post_edited web hook event
          expect(Jobs::EmitWebHookEvent.jobs.length).to eq(1)
          job_args = Jobs::EmitWebHookEvent.jobs[0]["args"].first

          expect(job_args["event_name"]).to eq("topic_edited")
          payload = JSON.parse(job_args["payload"])
          expect(payload["title"]).to eq("This is a new title for the topic")
        end

        it "emits topic and post webhooks when editing the title followed by the first post" do
          topic.update(user: user)
          topic.first_post.update(user: user)

          put "/t/#{topic.slug}/#{topic.id}.json",
              params: {
                title: "This is a new title for the topic",
              }

          topic.reload
          expect(topic.title).to eq("This is a new title for the topic")

          update_params = { post: { raw: "edited body", edit_reason: "typo" } }
          put "/posts/#{topic.first_post.id}.json", params: update_params

          # emits a topic_edited event and a post_edited web hook event
          expect(Jobs::EmitWebHookEvent.jobs.length).to eq(2)
          job_args = Jobs::EmitWebHookEvent.jobs[0]["args"].first

          expect(job_args["event_name"]).to eq("topic_edited")
          payload = JSON.parse(job_args["payload"])
          expect(payload["title"]).to eq("This is a new title for the topic")

          job_args = Jobs::EmitWebHookEvent.jobs[1]["args"].first

          expect(job_args["event_name"]).to eq("post_edited")
          payload = JSON.parse(job_args["payload"])
          expect(payload["raw"]).to eq("edited body")
        end
      end

      it "rejects stale title and tag edits and skips an unchanged category" do
        put "/t/#{topic.slug}/#{topic.id}.json",
            params: {
              title: "brand new title",
              original_title: "another title",
            }

        expect(response.status).to eq(409)
        expect(response.parsed_body["errors"].first).to eq(I18n.t("edit_conflict"))

        put "/t/#{topic.slug}/#{topic.id}.json",
            params: {
              tags: %w[tag1 tag2],
              original_tags: %w[tag3 tag4],
            }

        expect(response.status).to eq(409)
        expect(response.parsed_body["errors"].first).to eq(I18n.t("edit_conflict"))

        expect do
          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: topic.category_id }
        end.not_to change(PostRevision.all, :count)

        expect(response.status).to eq(200)
      end

      it "does not leak hidden or private-category targets via synonyms or original_tags" do
        SiteSetting.tagging_enabled = true
        SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

        public_tag = Fabricate(:tag, name: "vis-public")
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        secret_cat_tag = Fabricate(:tag, name: "vis-secret-cat")
        secret_cat_syn = Fabricate(:tag, name: "vis-cat-alias", target_tag: secret_cat_tag)
        CategoryTag.create!(category: private_category, tag: secret_cat_tag)

        topic.tags = [public_tag, secret_cat_tag]

        public_tag2 = Fabricate(:tag, name: "vis-public-2")
        put "/t/#{topic.slug}/#{topic.id}.json",
            params: {
              title: "Updated title without conflict",
              original_tags: [{ id: public_tag.id, name: public_tag.name }],
              tags: [
                { id: public_tag.id, name: public_tag.name },
                { id: public_tag2.id, name: public_tag2.name },
              ],
            },
            as: :json
        expect(response.status).to eq(200)
        expect(topic.reload.tags).to contain_exactly(public_tag, public_tag2, secret_cat_tag)

        put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: [secret_cat_syn.name] }
        expect(response.status).to eq(422)
        expect(response.body).not_to include(secret_cat_tag.name)

        other_topic = Fabricate(:post, user: topic.user).topic
        other_topic.tags = [public_tag]
        put "/t/#{other_topic.slug}/#{other_topic.id}.json", params: { tags: [secret_cat_syn.name] }
        expect(response.status).to eq(422)
        expect(response.body).not_to include(secret_cat_tag.name)
      end

      it "redacts hidden tag names from tag ID refusals and one-per-topic conflicts" do
        SiteSetting.tagging_enabled = true
        SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

        public_tag = Fabricate(:tag, name: "err-pub-1")
        public_tag2 = Fabricate(:tag, name: "err-pub-2")
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        secret_cat_tag = Fabricate(:tag, name: "err-secret-cat")
        CategoryTag.create!(category: private_category, tag: secret_cat_tag)

        topic.tags = [public_tag]
        put "/t/#{topic.id}/tags.json", params: { tags: [{ id: secret_cat_tag.id }] }, as: :json
        expect(response.status).to eq(422)
        expect(response.body).not_to include(secret_cat_tag.name)
        expect(topic.reload.tags).to contain_exactly(public_tag)

        staff_tag = Fabricate(:tag, name: "err-secret-staff")
        one_per_group =
          Fabricate(
            :tag_group,
            permissions: {
              "staff" => 1,
            },
            tags: [public_tag, public_tag2, staff_tag],
            one_per_topic: true,
          )
        Fabricate(:tag_group, permissions: { "everyone" => 1 }, tags: [public_tag, public_tag2])
        topic.category.update!(allowed_tag_groups: [one_per_group.name])
        topic.tags = [staff_tag]

        put "/t/#{topic.id}/tags.json", params: { tags: [{ id: public_tag.id }] }, as: :json
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("tags.limited_to_one_tag_from_group_without_names"),
        )
        expect(response.body).not_to include(staff_tag.name)

        put "/t/#{topic.id}/tags.json",
            params: {
              tags: [{ id: public_tag.id }, { id: public_tag2.id }],
            },
            as: :json
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t(
            "tags.limited_to_one_tag_from_group",
            tags: [public_tag.name, public_tag2.name].sort.join(", "),
          ),
        )
        expect(response.body).not_to include(staff_tag.name)
      end

      it "throws an error if it could not be saved" do
        PostRevisor.any_instance.stubs(:should_revise?).returns(false)
        put "/t/#{topic.slug}/#{topic.id}.json", params: { title: "brand new title" }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].first).to eq(
          I18n.t("activerecord.errors.models.topic.attributes.base.unable_to_update"),
        )
      end

      it "can update a topic to an uncategorized topic" do
        topic.update!(category: category)

        put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: "" }

        expect(response.status).to eq(200)
        expect(topic.reload.category_id).to eq(SiteSetting.uncategorized_category_id)
      end

      it "allows update on short non-slug url" do
        put "/t/#{topic.id}.json", params: { title: "This is a new title for the topic" }

        topic.reload
        expect(topic.title).to eq("This is a new title for the topic")
      end

      it "returns errors when the rate limit is exceeded" do
        EditRateLimiter.any_instance.expects(:performed!).raises(RateLimiter::LimitExceeded.new(60))

        put "/t/#{topic.slug}/#{topic.id}.json",
            params: {
              title: "This is a new title for the topic",
            }

        expect(response.status).to eq(429)
      end

      describe "when first post is locked" do
        it "requires staff to edit a locked first post, even with edit-all groups" do
          SiteSetting.edit_all_topic_groups = Group::AUTO_GROUPS[:trust_level_3]
          SiteSetting.edit_all_post_groups = Group::AUTO_GROUPS[:trust_level_4]
          user.update!(trust_level: 3)
          topic.first_post.update!(locked_by_id: admin.id)

          put "/t/#{topic.slug}/#{topic.id}.json", params: { title: topic.title + " hello" }

          expect(response.status).to eq(403)

          sign_in(admin)

          put "/t/#{topic.slug}/#{topic.id}.json", params: { title: topic.title + " hello" }
          expect(response.status).to eq(200)
        end
      end

      context "with tags" do
        before { SiteSetting.tagging_enabled = true }

        it "adds a parent required by the destination when resubmitting the same tag ID" do
          parent = Fabricate(:tag)
          topic.tags = [tag]
          group = Fabricate(:tag_group, tags: [tag], parent_tag_id: parent.id)
          destination =
            Fabricate(
              :category,
              allowed_tag_groups: [group.name],
              allow_global_tags: false,
              minimum_required_tags: 2,
            )

          put "/t/#{topic.id}.json", params: { category_id: destination.id, tags: [{ id: tag.id }] }

          expect(response.status).to eq(200)
          expect(topic.reload.category).to eq(destination)
          expect(topic.tags).to contain_exactly(tag, parent)
        end

        describe "tagging by name" do
          it "adds, creates, and removes tags by name, skipping revisions for unchanged tags" do
            expect do
              put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: [tag.name] }
            end.to change { topic.reload.first_post.revisions.count }.by(1)

            expect(response.status).to eq(200)
            expect(topic.tags.pluck(:id)).to contain_exactly(tag.id)

            expect do
              put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: [tag.name] }
            end.not_to change { topic.reload.first_post.revisions.count }

            expect(response.status).to eq(200)

            SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
            original_category_id = topic.category_id

            expect do
              put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: [tag.name, "newtag"] }
            end.to change { topic.reload.first_post.revisions.count }.by(1)

            expect(response.status).to eq(200)
            expect(topic.reload.tags.pluck(:name)).to contain_exactly(tag.name, "newtag")
            expect(topic.category_id).to eq(original_category_id)

            expect do
              put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: [""] }
            end.to change { topic.reload.first_post.revisions.count }.by(1)

            expect(response.status).to eq(200)
            expect(topic.tags).to eq([])
          end

          it "can change the category and create a new tag" do
            SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
            expect do
              put "/t/#{topic.slug}/#{topic.id}.json",
                  params: {
                    tags: ["newtag"],
                    category_id: category.id,
                  }
            end.to change { topic.reload.first_post.revisions.count }.by(1)

            expect(response.status).to eq(200)
            expect(topic.reload.tags.pluck(:name)).to contain_exactly("newtag")
            expect(topic.category_id).to eq(category.id)
          end

          it "can add a tag to wiki topic" do
            SiteSetting.edit_wiki_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
            topic.first_post.update!(wiki: true)
            sign_in(user_2)

            expect do
              put "/t/#{topic.id}/tags.json", params: { tags: [tag.name] }
            end.not_to change { topic.reload.first_post.revisions.count }

            expect(response.status).to eq(403)
            user_2.groups << Group.find_by(name: "trust_level_2")

            expect do put "/t/#{topic.id}/tags.json", params: { tags: [tag.name] } end.to change {
              topic.reload.first_post.revisions.count
            }.by(1)

            expect(response.status).to eq(200)
            expect(topic.tags.pluck(:id)).to contain_exactly(tag.id)
          end
        end

        it "validates tag limits and accepts empty, object-array, indexed-hash, and new-tag parameters" do
          expect(topic.tags).to be_empty

          put "/t/#{topic.id}/tags.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body["errors"]).to be_nil

          SiteSetting.max_tags_per_topic = 1

          put "/t/#{topic.slug}/#{topic.id}.json",
              params: {
                tags: [{ id: tag.id, name: tag.name }, {}],
              },
              as: :json

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to contain_exactly(
            I18n.t("tags.too_many_tags_for_topic", count: 1),
          )
          expect(topic.reload.tags).to be_empty

          expect do
            put "/t/#{topic.id}/tags.json", params: { tags: [{ id: tag.id, name: tag.name }] }
          end.to change { topic.reload.first_post.revisions.count }.by(1)

          expect(response.status).to eq(200)
          expect(topic.tags.pluck(:id)).to contain_exactly(tag.id)

          topic.tags.clear

          expect do
            put "/t/#{topic.id}/tags.json",
                params: {
                  tags: {
                    "0" => {
                      id: tag.id,
                      name: tag.name,
                    },
                  },
                }
          end.to change { topic.reload.first_post.revisions.count }.by(1)

          expect(response.status).to eq(200)
          expect(topic.tags.pluck(:id)).to contain_exactly(tag.id)

          SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

          expect do
            put "/t/#{topic.id}/tags.json", params: { tags: [{ name: "brand-new" }] }
          end.to change { topic.reload.first_post.revisions.count }.by(1)

          expect(response.status).to eq(200)
          expect(topic.reload.tags.pluck(:name)).to contain_exactly("brand-new")
        end

        context "with tag synonyms" do
          fab!(:canonical) { Fabricate(:tag, name: "apple-inc") }
          fab!(:aapl) { Fabricate(:tag, name: "aapl", target_tag: canonical) }
          fab!(:appl) { Fabricate(:tag, name: "appl", target_tag: canonical) }

          it "canonicalizes synonyms and skips unchanged revisions on both update routes" do
            put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: %w[aapl appl apple-inc] }

            expect(response.status).to eq(200)
            expect(response.parsed_body["tags"].map { |t| t["name"] }).to contain_exactly(
              "apple-inc",
            )
            expect(topic.reload.tags.pluck(:name)).to contain_exactly("apple-inc")

            expect do
              put "/t/#{topic.slug}/#{topic.id}.json",
                  params: {
                    tags: [
                      { id: aapl.id, name: "aapl" },
                      { id: appl.id, name: "appl" },
                      { id: canonical.id, name: "apple-inc" },
                    ],
                  }
            end.not_to change { topic.reload.first_post.revisions.count }

            expect(response.status).to eq(200)
            expect(response.parsed_body["tags"].map { |t| t["name"] }).to contain_exactly(
              "apple-inc",
            )

            expect do
              put "/t/#{topic.id}/tags.json",
                  params: {
                    tags: [
                      { id: aapl.id, name: "aapl" },
                      { id: appl.id, name: "appl" },
                      { id: canonical.id, name: "apple-inc" },
                    ],
                  }
            end.not_to change { topic.reload.first_post.revisions.count }

            expect(response.status).to eq(200)
            expect(response.parsed_body["tags"].map { |t| t["name"] }).to contain_exactly(
              "apple-inc",
            )
          end
        end

        it "updates object tags and records revisions only for changes" do
          SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
          topic.tags << tag

          expect do
            put "/t/#{topic.slug}/#{topic.id}.json",
                params: {
                  tags: [{ id: tag.id, name: tag.name }, { name: "new-tag" }],
                }
          end.to change { topic.reload.first_post.revisions.count }.by(1)

          expect(response.status).to eq(200)
          expect(topic.reload.tags.pluck(:name)).to contain_exactly(tag.name, "new-tag")

          expect do
            put "/t/#{topic.slug}/#{topic.id}.json",
                params: {
                  tags: [{ id: tag.id, name: tag.name }],
                }
          end.to change { topic.reload.first_post.revisions.count }.by(1)

          expect(response.status).to eq(200)
          expect(topic.reload.tags).to contain_exactly(tag)

          expect do
            put "/t/#{topic.slug}/#{topic.id}.json",
                params: {
                  tags: [{ id: tag.id, name: tag.name }],
                }
          end.not_to change { topic.reload.first_post.revisions.count }

          expect(response.status).to eq(200)

          expect do put "/t/#{topic.slug}/#{topic.id}.json" end.to_not change {
            topic.reload.tags.count
          }

          expect(response.status).to eq(200)

          expect do
            put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: [] }, as: :json
          end.to change { topic.reload.first_post.revisions.count }.by(1)

          expect(response.status).to eq(200)
          expect(topic.reload.tags).to be_empty

          expect do
            put "/t/#{topic.slug}/#{topic.id}.json", params: { tags: [] }, as: :json
          end.not_to change { topic.reload.first_post.revisions.count }

          expect(response.status).to eq(200)
        end
      end

      context "when topic is private" do
        before do
          topic.update!(
            archetype: Archetype.private_message,
            category: nil,
            allowed_users: [topic.user],
          )
        end

        context "when there are no changes" do
          it "skips revisions when the private message is unchanged" do
            expect do
              put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: topic.category_id }
            end.not_to change(PostRevision.all, :count)

            expect(response.status).to eq(200)
          end
        end
      end

      context "when updating to a category with restricted tags" do
        fab!(:restricted_category) { Fabricate(:category, user: post_author1) }
        fab!(:tag1, :tag)
        fab!(:tag2, :tag)
        fab!(:tag3, :tag)
        fab!(:tag_group_1) { Fabricate(:tag_group, tag_names: [tag1.name]) }
        fab!(:tag_group_2, :tag_group)

        fab!(:topic_tag) do
          topic.update!(tags: [tag1])
          topic.topic_tags.find_by!(tag_id: tag1.id)
        end

        before { SiteSetting.tagging_enabled = true }

        it "rejects categories disallowing current tags directly or through tag groups" do
          restricted_category.allowed_tags = [tag2.name]

          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: restricted_category.id }

          result = response.parsed_body

          expect(response.status).to eq(422)
          expect(result["errors"]).to be_present
          expect(topic.reload.category_id).not_to eq(restricted_category.id)

          restricted_category.allowed_tags = []
          tag_group_2.tags = [tag2]
          restricted_category.allowed_tag_groups = [tag_group_2.name]

          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: restricted_category.id }

          result = response.parsed_body

          expect(response.status).to eq(422)
          expect(result["errors"]).to be_present
          expect(topic.reload.category_id).not_to eq(restricted_category.id)
        end

        it "can change to a category allowing this topic current tags" do
          restricted_category.allowed_tags = [tag1.name]

          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: restricted_category.id }

          expect(response.status).to eq(200)
        end

        it "can change to a category allowing this topic current tags (through tag_group)" do
          tag_group_1.tags = [tag1]
          restricted_category.allowed_tag_groups = [tag_group_1.name]

          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: restricted_category.id }

          expect(response.status).to eq(200)
        end

        it "can change to a category allowing any tag" do
          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: category.id }

          expect(response.status).to eq(200)
        end

        it "can’t add a category-only tags from another category to a category" do
          restricted_category.allowed_tags = [tag2.name]

          put "/t/#{topic.slug}/#{topic.id}.json",
              params: {
                tags: [tag2.name],
                category_id: category.id,
              }

          result = response.parsed_body
          expect(response.status).to eq(422)
          expect(result["errors"]).to be_present
          expect(result["errors"][0]).to include(tag2.name)
          expect(topic.reload.category_id).not_to eq(restricted_category.id)
        end

        it "allows category change when topic has a hidden tag" do
          Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [tag1.name])

          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: category.id }

          expect(response.status).to eq(200)
          expect(topic.reload.tags).to include(tag1)
        end

        it "does not reveal a hidden current tag when a category change is rejected" do
          hidden_tag = Fabricate(:tag)
          Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
          topic.update!(tags: [hidden_tag])
          restricted_category.allowed_tags = [tag2.name]

          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: restricted_category.id }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"].first).not_to include(hidden_tag.name)
        end

        it "allows category change when topic has a read-only tag" do
          Fabricate(
            :tag_group,
            permissions: {
              "staff" => 1,
              "everyone" => 3,
            },
            tag_names: [tag3.name],
          )
          topic.update!(tags: [tag3])

          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: category.id }

          expect(response.status).to eq(200)
          expect(topic.reload.tags).to contain_exactly(tag3)
        end

        it "does not leak tag name when trying to use a staff tag" do
          Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [tag3.name])

          put "/t/#{topic.slug}/#{topic.id}.json",
              params: {
                tags: [tag3.name],
                category_id: category.id,
              }

          result = response.parsed_body
          expect(response.status).to eq(422)
          expect(result["errors"]).to be_present
          expect(result["errors"][0]).not_to include(tag3.name)
        end

        it "does not resolve hidden tags sent by ID" do
          Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [tag3.name])
          restricted_category.allowed_tags = [tag2.name]

          put "/t/#{topic.slug}/#{topic.id}.json",
              params: {
                tags: [{ id: tag2.id, name: tag2.name }, { id: tag3.id, name: "anything" }],
                category_id: restricted_category.id,
              }

          expect(response.status).to eq(200)
          expect(topic.reload.tags.map(&:name)).not_to include(tag3.name)
        end

        it "cleans tag parameters" do
          restricted_category.allowed_tags = [tag2.name]

          put "/t/#{topic.slug}/#{topic.id}.json",
              params: {
                tags: [""],
                category_id: restricted_category.id,
              }

          expect(response.status).to eq(200)
        end

        context "with content localization enabled" do
          fab!(:tag_localization) do
            Fabricate(:tag_localization, tag: tag1, locale: "ja", name: "タグ1")
          end

          before do
            SiteSetting.content_localization_enabled = true
            SiteSetting.content_localization_supported_locales = "en|ja"
            tag1.update!(locale: "en")
            user.update!(locale: "ja")
          end

          it "accepts localized tag objects and string tags when changing category" do
            restricted_category.allowed_tags = [tag1.name]

            put "/t/#{topic.slug}/#{topic.id}.json",
                params: {
                  tags: [{ id: tag1.id, name: "タグ1" }],
                  category_id: restricted_category.id,
                }

            expect(response.status).to eq(200)

            topic.update!(category_id: SiteSetting.uncategorized_category_id)

            put "/t/#{topic.slug}/#{topic.id}.json",
                params: {
                  tags: [tag1.name],
                  category_id: restricted_category.id,
                }

            expect(response.status).to eq(200)
          end

          it "can edit tags with localized tag names" do
            tag2 = Fabricate(:tag, name: "planning", locale: "en")
            Fabricate(:tag_localization, tag: tag2, locale: "ja", name: "計画")

            put "/t/#{topic.slug}/#{topic.id}.json",
                params: {
                  tags: [{ id: tag1.id, name: "タグ1" }, { id: tag2.id, name: "計画" }],
                }

            expect(response.status).to eq(200)
            expect(topic.reload.tags).to contain_exactly(tag1, tag2)
          end
        end
      end

      context "when allow_uncategorized_topics is false" do
        before { SiteSetting.allow_uncategorized_topics = false }

        it "can add a category to an uncategorized topic" do
          put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: category.id }

          expect(response.status).to eq(200)
          expect(topic.reload.category).to eq(category)
        end
      end

      it "can not clear the category when the guardian disallows the move" do
        topic.update!(category:)
        Guardian.any_instance.stubs(:can_move_topic_to_category?).returns(false)

        put "/t/#{topic.slug}/#{topic.id}.json", params: { category_id: nil }, as: :json

        expect(response.status).to eq(403)
        expect(topic.reload.category_id).to eq(category.id)
      end
    end

    describe "featured links" do
      fab!(:link_topic) { Fabricate(:topic, user: trust_level_1) }
      fab!(:link_post) { Fabricate(:post, user: post_author1, topic: link_topic) }

      before { sign_in(trust_level_1) }

      it "allows featured link edits only when enabled site-wide and for the category" do
        put "/t/#{link_topic.slug}/#{link_topic.id}.json",
            params: {
              featured_link: "https://discourse.org",
            }

        expect(response.status).to eq(200)
        expect(link_topic.reload.featured_link).to eq("https://discourse.org")

        put "/t/#{link_topic.slug}/#{link_topic.id}.json", params: { featured_link: nil }

        expect(response.status).to eq(200)
        expect(link_topic.reload.featured_link).to be_nil

        SiteSetting.topic_featured_link_enabled = false

        put "/t/#{link_topic.slug}/#{link_topic.id}.json",
            params: {
              featured_link: "https://discourse.org",
            }

        expect(response.status).to eq(422)
        expect(link_topic.reload.featured_link).to be_nil

        SiteSetting.topic_featured_link_enabled = true
        category.update!(topic_featured_link_allowed: false)
        link_topic.update!(category: category)

        put "/t/#{link_topic.slug}/#{link_topic.id}.json",
            params: {
              featured_link: "https://discourse.org",
            }

        expect(response.status).to eq(422)
        expect(link_topic.reload.featured_link).to be_nil

        link_topic.update!(
          category_id: SiteSetting.uncategorized_category_id,
          featured_link: "https://discourse.org",
        )

        put "/t/#{link_topic.slug}/#{link_topic.id}.json",
            params: {
              category_id: category.id,
              featured_link: nil,
            }

        expect(response.status).to eq(200)
        expect(link_topic.reload.category_id).to eq(category.id)
        expect(link_topic.featured_link).to be_nil
      end

      it "requires permission to set a link but allows a blank link in other edits" do
        link_topic.update!(user: trust_level_0)
        sign_in(trust_level_0)

        put "/t/#{link_topic.slug}/#{link_topic.id}.json",
            params: {
              featured_link: "https://discourse.org",
            }

        expect(response.status).to eq(422)
        expect(link_topic.reload.featured_link).to be_nil

        put "/t/#{link_topic.slug}/#{link_topic.id}.json",
            params: {
              title: "A brand new title for this topic",
              featured_link: nil,
            }

        expect(response.status).to eq(200)
        expect(link_topic.reload.title).to eq("A brand new title for this topic")
      end
    end
  end

  describe "#show_by_external_id" do
    fab!(:private_topic) do
      Fabricate(
        :private_message_topic,
        external_id: "private",
        user: post_author1,
        recipient: post_author2,
      )
    end
    fab!(:topic) { Fabricate(:topic, external_id: "asdf", user: post_author1) }

    it "redirects matching external IDs and returns 404 for missing IDs" do
      get "/t/external_id/asdf.json"
      expect(response.status).to eq(301)
      expect(response).to redirect_to(topic.relative_url + ".json")

      get "/t/external_id/fdsa.json"
      expect(response.status).to eq(404)
    end

    it "preserves allowed query parameters and omits invalid or zero-valued parameters" do
      get "/t/external_id/asdf.json", params: { filter_top_level_replies: true }
      expect(response.status).to eq(301)
      expect(response).to redirect_to("#{topic.relative_url}.json?filter_top_level_replies=true")

      get "/t/external_id/asdf.json", params: { not_valid: true }
      expect(response.status).to eq(301)
      expect(response).to redirect_to(topic.relative_url + ".json")

      get "/t/external_id/asdf.json", params: { filter_top_level_replies: true, post_number: 9999 }
      expect(response.status).to eq(301)
      expect(response).to redirect_to(
        "#{topic.relative_url}/9999.json?filter_top_level_replies=true",
      )

      get "/t/external_id/asdf.json",
          params: {
            filter_top_level_replies: true,
            print: true,
            preview_theme_id: 9999,
            preview_color_scheme_id: 1,
            preview_dark_color_scheme_id: 2,
            include_raw: true,
          }
      expect(response.status).to eq(301)
      expect(response).to redirect_to(
        "#{topic.relative_url}.json?print=true&filter_top_level_replies=true&preview_theme_id=9999&preview_color_scheme_id=1&preview_dark_color_scheme_id=2&include_raw=true",
      )

      get "/t/external_id/asdf.json", params: { page: "0" }
      expect(response).to redirect_to("#{topic.relative_url}.json")

      get "/t/external_id/asdf.json", params: { page: "00" }
      expect(response).to redirect_to("#{topic.relative_url}.json")

      get "/t/external_id/asdf.json", params: { page: "abc" }
      expect(response).to redirect_to("#{topic.relative_url}.json")
    end

    describe "when user does not have access to the topic" do
      it "returns a not-found response" do
        sign_in(user)

        get "/t/external_id/private.json"

        expect(response.status).to eq(403)
        expect(response.body).to include(I18n.t("invalid_access"))
      end
    end
  end

  describe "topic access errors with detailed_404 disabled" do
    it "returns not found for inaccessible and nonexistent topics on secondary topic endpoints" do
      SiteSetting.detailed_404 = false
      sign_in(user)

      private_message = Fabricate(:private_message_topic, user: admin, recipient: moderator)
      nonexistent_topic_id = Topic.maximum(:id) + 10_000
      requests = {
        "GET /t/:topic_id/wordpress.json" => ->(topic_id) do
          get "/t/#{topic_id}/wordpress.json", params: { best: 1 }
        end,
        "GET /t/:topic_id/post_ids.json" => ->(topic_id) { get "/t/#{topic_id}/post_ids.json" },
        "GET /t/:topic_id/posts.json" => ->(topic_id) { get "/t/#{topic_id}/posts.json" },
        "PUT /t/:id/archive-message.json" => ->(topic_id) do
          put "/t/#{topic_id}/archive-message.json"
        end,
        "PUT /t/:id/move-to-inbox.json" => ->(topic_id) { put "/t/#{topic_id}/move-to-inbox.json" },
        "PUT /t/:id/publish.json" => ->(topic_id) do
          put "/t/#{topic_id}/publish.json", params: { destination_category_id: category.id }
        end,
        "PUT /t/:topic_id/slow_mode.json" => ->(topic_id) do
          put "/t/#{topic_id}/slow_mode.json", params: { seconds: "3600" }
        end,
        "POST /t/:topic_id/notifications.json" => ->(topic_id) do
          post "/t/#{topic_id}/notifications.json",
               params: {
                 notification_level: NotificationLevels.topic_levels[:watching],
               }
        end,
      }

      requests.each do |description, perform_request|
        perform_request.call(private_message.id)
        expect(response.status).to eq(404), description
        expect(response.parsed_body["error_type"]).to eq("not_found"), description

        perform_request.call(nonexistent_topic_id)
        expect(response.status).to eq(404), description
        expect(response.parsed_body["error_type"]).to eq("not_found"), description
      end
    end
  end

  describe "#post_ids" do
    fab!(:post) { Fabricate(:post, user: post_author1) }
    fab!(:topic) { post.topic }
    fab!(:post2) { Fabricate(:post, user: post_author2, topic:, percent_rank: 0.2) }
    fab!(:post3) { Fabricate(:post, user: post_author3, topic:, percent_rank: 0.5) }

    before { TopicView.stubs(:chunk_size).returns(1) }

    after { TopicView.custom_filters.clear }

    it "returns post ids after the given post and applies post filters" do
      get "/t/#{topic.id}/post_ids.json", params: { post_number: post.post_number }
      expect(response.status).to eq(200)
      expect(response.parsed_body["post_ids"]).to eq([post2.id, post3.id])

      get "/t/#{topic.id}/post_ids.json",
          params: {
            post_number: post.post_number,
            username_filters: post2.user.username,
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["post_ids"]).to eq([post2.id])

      get "/t/#{topic.id}/post_ids.json",
          params: {
            post_number: post.post_number,
            filter: "summary",
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["post_ids"]).to eq([post2.id])

      TopicView.add_custom_filter("percent") { |posts, _topic_view| posts.where(percent_rank: 0.5) }

      get "/t/#{topic.id}.json", params: { post_number: post.post_number, filter: "percent" }
      expect(response.status).to eq(200)
      expect(
        response.parsed_body["post_stream"]["posts"].map { |post_json| post_json["id"] },
      ).to eq([post3.id])
    end
  end

  describe "#posts" do
    fab!(:post) { Fabricate(:post, user: post_author1) }
    fab!(:topic) { post.topic }

    after { Discourse.redis.flushdb }

    it "returns the first post, optionally with raw and suggested topics" do
      create_post(user: user_2)

      get "/t/#{topic.id}/posts.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["post_stream"]["posts"].first["id"]).to eq(post.id)
      expect(response.parsed_body["suggested_topics"]).to eq(nil)

      get "/t/#{topic.id}/posts.json?include_suggested=true"
      expect(response.parsed_body["suggested_topics"]).not_to eq(nil)

      get "/t/#{topic.id}/posts.json?include_raw=true&post_id[]=#{post.id}"
      expect(response.status).to eq(200)
      expect(response.parsed_body["post_stream"]["posts"].first["raw"]).to eq(post.raw)
    end

    it "omits reply-to user names when names are disabled" do
      SiteSetting.enable_names = false
      post.user.update!(name: "Hidden Reply Target")
      reply =
        Fabricate(
          :post,
          topic: topic,
          user: post_author2,
          reply_to_post_number: post.post_number,
          reply_to_user_id: post.user_id,
        )

      get "/t/#{topic.id}/posts.json", params: { post_ids: [reply.id] }

      expect(response.status).to eq(200)
      posts = response.parsed_body["post_stream"]["posts"]
      reply_post = posts.find { |post_json| post_json["id"] == reply.id }
      reply_to_user = reply_post["reply_to_user"]

      expect(reply_to_user).to include("id" => post.user_id, "username" => post.user.username)
      expect(reply_to_user).not_to have_key("name")
      expect(response.body).not_to include(post.user.name)
    end

    def reply_json_for(reply)
      get "/t/#{topic.id}/posts.json", params: { post_ids: [reply.id] }

      expect(response.status).to eq(200)
      response.parsed_body["post_stream"]["posts"].find { |post_json| post_json["id"] == reply.id }
    end

    it "omits reply-to details when the parent post became a whisper, except for whisperers" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      parent = Fabricate(:post, topic: topic, user: post_author2)
      reply =
        Fabricate(
          :post,
          topic: topic,
          user: post_author3,
          reply_to_post_number: parent.post_number,
          reply_to_user_id: parent.user_id,
        )
      parent.revise(admin, post_type: Post.types[:whisper])

      sign_in(user)
      expect(reply_json_for(reply).keys).not_to include("reply_to_user", "reply_to_post_number")

      sign_in(admin)
      expect(reply_json_for(reply)).to include(
        "reply_to_post_number" => parent.post_number,
        "reply_to_user" => a_hash_including("username" => parent.user.username),
      )
    end

    it "keeps reply-to details when the parent post is hidden" do
      parent = Fabricate(:post, topic: topic, user: post_author2, hidden: true)
      reply =
        Fabricate(
          :post,
          topic: topic,
          user: post_author3,
          reply_to_post_number: parent.post_number,
          reply_to_user_id: parent.user_id,
        )

      sign_in(user)

      expect(reply_json_for(reply)).to include(
        "reply_to_post_number" => parent.post_number,
        "reply_to_user" => a_hash_including("username" => parent.user.username),
      )
    end

    it "runs the same number of queries for one or many replies to a whisper parent" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      parent = Fabricate(:post, topic: topic, user: post_author2)
      replies =
        [post_author3, post_author4, post_author5].map do |author|
          Fabricate(
            :post,
            topic: topic,
            user: author,
            reply_to_post_number: parent.post_number,
            reply_to_user_id: parent.user_id,
          )
        end
      parent.revise(admin, post_type: Post.types[:whisper])
      sign_in(user)
      get "/t/#{topic.id}/posts.json", params: { post_ids: replies.map(&:id) }

      queries_for_one =
        track_sql_queries do
          get "/t/#{topic.id}/posts.json", params: { post_ids: [replies.first.id] }
        end
      queries_for_many =
        track_sql_queries do
          get "/t/#{topic.id}/posts.json", params: { post_ids: replies.map(&:id) }
        end

      expect(response.parsed_body["post_stream"]["posts"].flat_map(&:keys)).not_to include(
        "reply_to_user",
        "reply_to_post_number",
      )
      expect(queries_for_many.count).to eq(queries_for_one.count)
    end

    it "applies username and summary filters" do
      post2 = Fabricate(:post, user: post_author2, topic: topic, percent_rank: 0.2)
      Fabricate(:post, user: post_author3, topic: topic)
      TopicView.stubs(:chunk_size).returns(2)

      get "/t/#{topic.id}/posts.json",
          params: {
            post_number: post.post_number,
            username_filters: post2.user.username,
            asc: true,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["post_stream"]["posts"].first["id"]).to eq(post2.id)

      get "/t/#{topic.id}/posts.json",
          params: {
            post_number: post.post_number,
            filter: "summary",
            asc: true,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["post_stream"]["posts"].first["id"]).to eq(post2.id)
    end

    describe "#posts with content localization" do
      fab!(:localized_post) do
        post = Fabricate(:post, user:, locale: "en", cooked: "<p>Original EN</p>")
        Fabricate(:post_localization, post:, locale: "ja", cooked: "<p>Translated JA</p>")
        post
      end
      fab!(:localized_topic) { localized_post.topic }
      fab!(:localized_post2) do
        post =
          Fabricate(
            :post,
            user:,
            topic: localized_topic,
            locale: "ja",
            cooked: "<p>Original 2 JA</p>",
          )
        Fabricate(:post_localization, post:, locale: "en", cooked: "<p>Translated 2 EN</p>")
        post
      end

      before do
        SiteSetting.content_localization_enabled = true
        I18n.locale = "en"
      end

      it "returns translated posts unless automatic translation is disabled by cookie" do
        get "/t/#{localized_topic.id}/posts.json"

        expect(response.status).to eq(200)
        posts = response.parsed_body["post_stream"]["posts"]
        expect(posts.first["cooked"]).to eq("<p>Original EN</p>")
        expect(posts.second["cooked"]).to eq("<p>Translated 2 EN</p>")

        get "/t/#{localized_topic.id}/posts.json", params: { post_ids: [localized_post2.id] }

        expect(response.status).to eq(200)
        posts = response.parsed_body["post_stream"]["posts"]
        expect(posts.first["cooked"]).to eq("<p>Translated 2 EN</p>")

        cookies[ContentLocalization::AUTOMATICALLY_TRANSLATE_COOKIE] = "false"

        get "/t/#{localized_topic.id}/posts.json"

        expect(response.status).to eq(200)
        posts = response.parsed_body["post_stream"]["posts"]
        expect(posts.first["cooked"]).to eq("<p>Original EN</p>")
        expect(posts.second["cooked"]).to eq("<p>Original 2 JA</p>")

        get "/t/#{localized_topic.id}/posts.json", params: { post_ids: [localized_post2.id] }

        expect(response.status).to eq(200)
        posts = response.parsed_body["post_stream"]["posts"]
        expect(posts.first["cooked"]).to eq("<p>Original 2 JA</p>")
      end
    end
  end

  describe "#feed" do
    fab!(:topic) { Fabricate(:post, user: post_author1).topic }

    it "renders the rss feed with crawler headers and sanitized links" do
      get "/t/foo/#{topic.id}.rss"
      expect(response.status).to eq(200)
      expect(response.media_type).to eq("application/rss+xml")

      # our RSS feed is full of post 1/2/3/4/5 links, we do not want it included
      # in the index, and do not want links followed
      # this allows us to remove it while allowing via robots.txt
      expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")

      topic.update!(title: "This is a big topic title with a ")
      get "/t/foo/#{topic.id}.rss"
      expect(response.status).to eq(200)
      expect(response.body).to_not include("")

      set_subfolder "/forum"
      get "/t/foo/#{topic.id}.rss"
      expect(response.status).to eq(200)
      expect(response.body).to_not include("/forum/forum")
      expect(response.body).to include("http://test.localhost/forum/t/#{topic.slug}")
    end

    it "returns 404 when every post is deleted" do
      topic.posts.each(&:trash!)

      get "/t/foo/#{topic.id}.rss"

      expect(response.status).to eq(404)
    end

    it "returns 404 when the topic is deleted but its posts are live" do
      topic.trash!

      get "/t/foo/#{topic.id}.rss"

      expect(response.status).to eq(404)
    end

    context "when the first post is hidden" do
      fab!(:hidden_topic) do
        Fabricate(:post, user: post_author1, raw: "this is the secret hidden body text").topic
      end

      before { hidden_topic.first_post.hide!(PostActionType.types[:off_topic]) }

      it "does not leak the hidden first post body in the channel description" do
        get "/t/foo/#{hidden_topic.id}.rss"

        expect(response.status).to eq(200)
        expect(response.body).not_to include("this is the secret hidden body text")
      end
    end
  end

  describe "#make_banner" do
    it "needs you to be a staff member" do
      tl4_topic = Fabricate(:topic, user: sign_in(trust_level_4))
      put "/t/#{tl4_topic.id}/make-banner.json"
      expect(response).to be_forbidden
    end

    describe "when logged in" do
      it "changes the topic archetype to 'banner'" do
        admin_topic = Fabricate(:topic, user: sign_in(admin))

        put "/t/#{admin_topic.id}/make-banner.json"
        expect(response.status).to eq(200)
        admin_topic.reload
        expect(admin_topic.archetype).to eq(Archetype.banner)
      end
    end
  end

  describe "#remove_banner" do
    it "needs you to be a staff member" do
      tl4_topic = Fabricate(:topic, user: sign_in(trust_level_4), archetype: Archetype.banner)
      put "/t/#{tl4_topic.id}/remove-banner.json"
      expect(response).to be_forbidden
    end

    describe "when logged in" do
      it "resets the topic archetype" do
        admin_topic = Fabricate(:topic, user: sign_in(admin), archetype: Archetype.banner)

        put "/t/#{admin_topic.id}/remove-banner.json"
        expect(response.status).to eq(200)
        admin_topic.reload
        expect(admin_topic.archetype).to eq(Archetype.default)
      end
    end
  end

  describe "removing private message participants" do
    fab!(:creator) { Fabricate(:user, trust_level: 2) }
    fab!(:recipient, :user)
    fab!(:recipient_group, :group)
    fab!(:private_topic) do
      Fabricate(
        :private_message_topic,
        user: creator,
        topic_allowed_users: [
          Fabricate.build(:topic_allowed_user, user: creator),
          Fabricate.build(:topic_allowed_user, user: recipient),
        ],
        topic_allowed_groups: [Fabricate.build(:topic_allowed_group, group: recipient_group)],
      )
    end

    it "prevents a removed creator from removing an allowed user or group" do
      recipient_group.add(user_2)
      sign_in(admin)
      put "/t/#{private_topic.id}/remove-allowed-user.json", params: { username: creator.username }
      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq("OK")
      expect(creator.guardian.can_see?(private_topic)).to eq(false)

      sign_in(creator)

      put "/t/#{private_topic.id}/remove-allowed-user.json",
          params: {
            username: recipient.username,
          }
      expect(response.status).to eq(403)
      expect(response.parsed_body["errors"]).to be_present
      expect(private_topic.allowed_users.reload).to contain_exactly(recipient)
      expect(recipient.guardian.can_see?(private_topic)).to eq(true)

      put "/t/#{private_topic.id}/remove-allowed-group.json", params: { name: recipient_group.name }
      expect(response.status).to eq(403)
      expect(response.parsed_body["errors"]).to be_present
      expect(private_topic.allowed_groups.reload).to contain_exactly(recipient_group)
      expect(user_2.guardian.can_see?(private_topic)).to eq(true)
    end
  end

  describe "#remove_allowed_user" do
    it "admin can be removed from a pm" do
      sign_in(admin)
      pm = Fabricate(:private_message_topic, user: user, recipient: admin)

      put "/t/#{pm.id}/remove-allowed-user.json", params: { username: admin.username }

      expect(response.status).to eq(200)
      expect(TopicAllowedUser.where(topic_id: pm.id, user_id: admin.id).first).to eq(nil)
    end
  end

  describe "#bulk" do
    it "needs you to be logged in" do
      put "/topics/bulk.json"
      expect(response.status).to eq(403)
    end

    describe "when logged in" do
      fab!(:topic_2, :topic)

      before { sign_in(user) }

      let(:operation) { { type: "change_category", category_id: "1", silent: true } }
      let(:topic_ids) { [1, 2, 3] }

      it "validates the topic ids and operation params" do
        put "/topics/bulk.json", params: { operation: operation }
        expect(response.status).to eq(400)

        put "/topics/bulk.json", params: { topic_ids: topic_ids }
        expect(response.status).to eq(400)

        put "/topics/bulk.json", params: { topic_ids: topic_ids, operation: {} }
        expect(response.status).to eq(400)

        put "/topics/bulk.json",
            params: {
              topic_ids: topic_ids,
              operation: {
                type: "not_a_real_operation",
              },
            }
        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to be_present
      end

      it "deletes topics for a member of delete_all_posts_and_topics_allowed_groups" do
        group = Fabricate(:group)
        group.add(user)
        SiteSetting.delete_all_posts_and_topics_allowed_groups = "1|2|#{group.id}"
        target_topic = Fabricate(:topic_with_op, user: post_author1)

        put "/topics/bulk.json",
            params: {
              topic_ids: [target_topic.id],
              operation: {
                type: "delete",
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["topic_ids"]).to contain_exactly(target_topic.id)
        expect(target_topic.reload.trashed?).to eq(true)
      end

      it "dismisses posts in nested subcategories and tagged topics as read" do
        SiteSetting.max_category_nesting = 3
        subcategory = Fabricate(:category, parent_category_id: category.id)
        sub_subcategory = Fabricate(:category, parent_category_id: subcategory.id)
        subcategory_topic = Fabricate(:topic, category: subcategory)
        sub_subcategory_topic = Fabricate(:topic, category: sub_subcategory)

        [subcategory_topic, sub_subcategory_topic].each do |dismissed_topic|
          create_post(user: user, topic_id: dismissed_topic.id)
          create_post(user: post_author2, topic_id: dismissed_topic.id)
        end

        put "/topics/bulk.json",
            params: {
              category_id: category.id,
              include_subcategories: true,
              filter: "unread",
              operation: {
                type: "dismiss_posts",
              },
            }

        expect(response.status).to eq(200)
        expect(TopicUser.get(subcategory_topic, user).last_read_post_number).to eq(2)
        expect(TopicUser.get(sub_subcategory_topic, user).last_read_post_number).to eq(2)
      end

      it "dismisses tagged topics as read" do
        TopicTag.create!(topic_id: topic.id, tag_id: tag.id)

        post1 = create_post(user: user, topic_id: topic.id)
        create_post(user: post_author2, topic_id: topic.id)

        put "/topics/bulk.json",
            params: {
              tag_name: tag.name,
              filter: "unread",
              operation: {
                type: "dismiss_posts",
              },
            }

        expect(response.status).to eq(200)
        expect(TopicUser.get(post1.topic, post1.user).last_read_post_number).to eq(2)
      end

      it "does not match topics by a restricted tag_name" do
        hidden_tag = Fabricate(:tag, name: "bulk-hidden-tag")
        Fabricate(
          :tag_group,
          permissions: {
            "staff" => TagGroupPermission.permission_types[:full],
          },
          tags: [hidden_tag],
        )
        TopicTag.create!(topic_id: topic.id, tag_id: hidden_tag.id)

        post1 = create_post(user: user, topic_id: topic.id)
        create_post(user: post_author2, topic_id: topic.id)

        put "/topics/bulk.json",
            params: {
              tag_name: hidden_tag.name,
              filter: "unread",
              operation: {
                type: "dismiss_posts",
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["topic_ids"]).to eq([])
        expect(TopicUser.get(post1.topic, post1.user).last_read_post_number).to eq(1)
      end

      it "appends tags by id and by name" do
        SiteSetting.tagging_enabled = true
        SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
        tag_by_id = Fabricate(:tag)
        tag_by_name = Fabricate(:tag)
        topic_by_id = Fabricate(:topic_with_op, user: user)
        topic_by_name = Fabricate(:topic_with_op, user: user)

        put "/topics/bulk.json",
            params: {
              topic_ids: [topic_by_id.id],
              operation: {
                type: "append_tags",
                tag_ids: [tag_by_id.id],
              },
            }

        expect(response.status).to eq(200)
        expect(topic_by_id.reload.tags).to include(tag_by_id)

        put "/topics/bulk.json",
            params: {
              topic_ids: [topic_by_name.id],
              operation: {
                type: "append_tags",
                tags: [tag_by_name.name],
              },
            }

        expect(response.status).to eq(200)
        expect(topic_by_name.reload.tags).to include(tag_by_name)
      end

      it "manages tags with add, remove, replace and remove_all_tags" do
        SiteSetting.tagging_enabled = true
        SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
        tag_1 = Fabricate(:tag)
        tag_2 = Fabricate(:tag)
        tag_3 = Fabricate(:tag)
        tag_4 = Fabricate(:tag)
        topics = [
          Fabricate(:topic_with_op, user: user, tags: [tag_1, tag_2]),
          Fabricate(:topic_with_op, user: user, tags: [tag_2, tag_3]),
          Fabricate(:topic_with_op, user: user, tags: [tag_1]),
        ]

        put "/topics/bulk.json",
            params: {
              topic_ids: topics.map(&:id),
              operation: {
                type: "manage_tags",
                add_tag_ids: [tag_4.id],
                remove_tag_ids: [tag_2.id],
                replace_tags: [{ from_tag_id: tag_1.id, to_tag_id: tag_3.id }],
              },
            }

        expect(response.status).to eq(200)
        topics.each do |managed_topic|
          expect(managed_topic.reload.tags).to contain_exactly(tag_3, tag_4)
        end

        put "/topics/bulk.json",
            params: {
              topic_ids: topics.map(&:id),
              operation: {
                type: "manage_tags",
                remove_all_tags: true,
              },
            }

        expect(response.status).to eq(200)
        topics.each { |managed_topic| expect(managed_topic.reload.tags).to be_empty }
      end

      it "includes errors in the response when operations partially fail" do
        sign_in(Fabricate(:moderator))

        restricted_tag = Fabricate(:tag, name: "restricted-tag")
        source_category = Fabricate(:category, tags: [restricted_tag])
        destination_category = Fabricate(:category, tags: [Fabricate(:tag, name: "other-tag")])
        topic_with_tag = Fabricate(:topic, category: source_category, tags: [restricted_tag])
        Fabricate(:post, topic: topic_with_tag)

        put "/topics/bulk.json",
            params: {
              topic_ids: [topic_with_tag.id],
              operation: {
                type: "change_category",
                category_id: destination_category.id,
              },
            }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["topic_ids"]).to eq([])
        expect(json["errors"]).to be_present
        expect(json["errors"].values.sum).to eq(1)
      end

      context "with private message" do
        fab!(:group) do
          Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone]).tap do |g|
            g.add(user_2)
          end
        end

        fab!(:group_message) do
          create_post(
            user: user,
            target_group_names: [group.name],
            archetype: Archetype.private_message,
          ).topic.tap { |group_topic| create_post(user: user, topic: group_topic) }
        end

        fab!(:private_message) do
          create_post(
            user: user,
            target_usernames: [user_2.username],
            archetype: Archetype.private_message,
          ).topic.tap { |message_topic| create_post(user: user, topic: message_topic) }
        end

        fab!(:private_message_2) do
          create_post(
            user: user,
            target_usernames: [user_2.username],
            archetype: Archetype.private_message,
          ).topic.tap { |message_topic| create_post(user: user, topic: message_topic) }
        end

        fab!(:group_pm_topic_user) do
          TopicUser
            .find_by(user: user_2, topic: group_message)
            .tap { |topic_user| topic_user.update!(last_read_post_number: 1) }
        end

        fab!(:regular_pm_topic_user) do
          TopicUser
            .find_by(user: user_2, topic: private_message)
            .tap { |topic_user| topic_user.update!(last_read_post_number: 1) }
        end

        fab!(:regular_pm_topic_user_2) do
          TopicUser
            .find_by(user: user_2, topic: private_message_2)
            .tap { |topic_user| topic_user.update!(last_read_post_number: 1) }
        end

        before { sign_in(user_2) }

        it "can dismiss all user and group private message topics" do
          expect do
            put "/topics/bulk.json",
                params: {
                  filter: "unread",
                  operation: {
                    type: "dismiss_posts",
                  },
                  private_message_inbox: "all",
                }

            expect(response.status).to eq(200)
          end.to change { group_pm_topic_user.reload.last_read_post_number }.from(1).to(
            2,
          ).and change { regular_pm_topic_user.reload.last_read_post_number }.from(1).to(2)
        end

        it "dismisses the personal inbox across pagination without dismissing group messages" do
          stub_const(TopicQuery, "DEFAULT_PER_PAGE_COUNT", 1) do
            put "/topics/bulk.json",
                params: {
                  filter: "unread",
                  operation: {
                    type: "dismiss_posts",
                  },
                  private_message_inbox: "user",
                }

            expect(response.status).to eq(200)
          end

          expect(regular_pm_topic_user.reload.last_read_post_number).to eq(2)
          expect(regular_pm_topic_user_2.reload.last_read_post_number).to eq(2)
          expect(group_pm_topic_user.reload.last_read_post_number).to eq(1)
        end

        it "dismisses the group inbox without dismissing personal messages" do
          put "/topics/bulk.json",
              params: {
                filter: "unread",
                operation: {
                  type: "dismiss_posts",
                },
                private_message_inbox: "group",
                group_name: group.name,
              }

          expect(response.status).to eq(200)
          expect(group_pm_topic_user.reload.last_read_post_number).to eq(2)
          expect(regular_pm_topic_user.reload.last_read_post_number).to eq(1)
          expect(regular_pm_topic_user_2.reload.last_read_post_number).to eq(1)
        end

        it "returns not found for an invalid or restricted group" do
          put "/topics/bulk.json",
              params: {
                filter: "unread",
                operation: {
                  type: "dismiss_posts",
                },
                private_message_inbox: "group",
                group_name: "randomgroup",
              }
          expect(response.status).to eq(404)

          sign_in(user)

          put "/topics/bulk.json",
              params: {
                filter: "unread",
                operation: {
                  type: "dismiss_posts",
                },
                private_message_inbox: "group",
                group_name: group.name,
              }
          expect(response.status).to eq(404)
        end
      end

      it "can find unread" do
        # mark all unread muted
        put "/topics/bulk.json",
            params: {
              filter: "unread",
              operation: {
                type: :change_notification_level,
                notification_level_id: 0,
              },
            }

        expect(response.status).to eq(200)
      end

      it "delegates work to `TopicsBulkAction`" do
        topics_bulk_action = mock
        TopicsBulkAction
          .expects(:new)
          .with(user, topic_ids, operation, group: nil)
          .returns(topics_bulk_action)
        topics_bulk_action.expects(:perform!)

        put "/topics/bulk.json", params: { topic_ids: topic_ids, operation: operation }
      end

      it "validates explicit topic ids before processing them" do
        put "/topics/bulk.json", params: { topic_ids: "1", operation: operation }
        expect(response.parsed_body["errors"].first).to match(
          /Expecting topic_ids to contain a list/,
        )

        put "/topics/bulk.json", params: { topic_ids: [1], operation: operation }
        expect(response.parsed_body["errors"]).to eq(nil)

        sign_in(trust_level_0)

        put "/topics/bulk.json",
            params: {
              topic_ids: Array.new(5, 0),
              operation: {
                type: "dismiss_posts",
              },
            },
            as: :json

        expect(response.status).to eq(200)
        expect(response.parsed_body["topic_ids"].size).to eq(1)
        expect(response.parsed_body["topic_ids"].first).to eq(0)

        put "/topics/bulk.json",
            params: {
              topic_ids: (1..1_001).to_a,
              operation: {
                type: "dismiss_posts",
              },
            },
            as: :json

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"].first).to include(
          I18n.t("topics_bulk_action.too_many_topic_ids", limit: 1_000),
        )
      end

      it "can pin multiple topics with pinned_until and unpin them" do
        sign_in(moderator)
        pinned_until = 3.days.from_now.beginning_of_minute.iso8601

        put "/topics/bulk.json",
            params: {
              topic_ids: [topic.id, topic_2.id],
              operation: {
                type: "pin",
                pinned_globally: false,
                pinned_until: pinned_until,
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["topic_ids"]).to contain_exactly(topic.id, topic_2.id)
        expect(topic.reload.pinned_until).to be_within_one_second_of(Time.parse(pinned_until))
        expect(topic_2.reload.pinned_until).to be_within_one_second_of(Time.parse(pinned_until))

        put "/topics/bulk.json",
            params: {
              topic_ids: [topic.id, topic_2.id],
              operation: {
                type: "unpin",
              },
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["topic_ids"]).to contain_exactly(topic.id, topic_2.id)
      end

      it "respects the tracked parameter" do
        # untracked topic
        CategoryUser.set_notification_level_for_category(
          user,
          NotificationLevels.all[:regular],
          category.id,
        )
        create_post(user: user, topic_id: topic.id)
        topic.update!(category_id: category.id)
        create_post(user: post_author2, topic_id: topic.id)

        # tracked topic
        CategoryUser.set_notification_level_for_category(
          user,
          NotificationLevels.all[:tracking],
          tracked_category.id,
        )
        tracked_topic = create_post(user: user).topic
        tracked_topic.update!(category_id: tracked_category.id)
        create_post(user: post_author2, topic_id: tracked_topic.id)

        put "/topics/bulk.json",
            params: {
              filter: "unread",
              operation: {
                type: "dismiss_posts",
              },
              tracked: true,
            }

        expect(response.status).to eq(200)
        expect(TopicUser.get(topic, user).last_read_post_number).to eq(topic.posts.count - 1)
        expect(TopicUser.get(tracked_topic, user).last_read_post_number).to eq(
          tracked_topic.posts.count,
        )
      end
    end
  end

  describe "#remove_bookmarks" do
    it "requires login and returns not found for inaccessible topics" do
      put "/t/1/remove_bookmarks.json"
      expect(response.status).to eq(403)

      sign_in(user_2)
      private_message = Fabricate(:private_message_topic, user: user, recipient: post_author1)
      missing_topic_id = Topic.maximum(:id) + 1

      put "/t/#{private_message.id}/remove_bookmarks.json"
      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")

      put "/t/#{missing_topic_id}/remove_bookmarks.json"
      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")
    end

    it "removes bookmarks with reminders from non-first posts" do
      sign_in(user)
      topic = Fabricate(:topic_with_op, user: user)
      reply = Fabricate(:post, topic: topic, user: user)
      Fabricate(:bookmark, user: user, bookmarkable: topic.first_post)
      Fabricate(:bookmark, user: user, bookmarkable: reply)

      put "/t/#{topic.id}/remove_bookmarks.json"

      expect(Bookmark.where(user: user).count).to eq(0)
      expect(Bookmark.for_user_in_topic(user.id, topic.id).count).to eq(0)
    end
  end

  describe "#bookmark" do
    it "returns not found for inaccessible private messages" do
      sign_in(user_2)
      private_message = Fabricate(:private_message_topic, user: user, recipient: post_author1)
      missing_topic_id = Topic.maximum(:id) + 1

      put "/t/#{private_message.id}/bookmark.json"
      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")

      put "/t/#{missing_topic_id}/bookmark.json"
      expect(response.status).to eq(404)
      expect(response.parsed_body["error_type"]).to eq("not_found")
    end

    it "creates a topic bookmark and rejects duplicates" do
      sign_in(user)
      topic = Fabricate(:topic_with_op, user: user)

      put "/t/#{topic.id}/bookmark.json"

      expect(Bookmark.find_by(user_id: user.id).bookmarkable_id).to eq(topic.id)

      put "/t/#{topic.id}/bookmark.json"
      expect(response.status).to eq(400)
    end
  end
end
