# frozen_string_literal: true

RSpec.describe PostsController do
  fab!(:admin)
  fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user_trust_level_0, :trust_level_0)
  fab!(:user_trust_level_1, :trust_level_1)
  fab!(:category)
  fab!(:topic)
  fab!(:post_by_user) { Fabricate(:post, user: user) }
  let(:public_post) { Fabricate(:post, user: user, topic: topic) }
  let(:topicless_post) { Fabricate(:post, user: user, raw: "<p>Car 54, where are you?</p>") }

  let(:private_topic) { Fabricate(:topic, archetype: Archetype.private_message, category_id: nil) }
  let(:private_post) { Fabricate(:post, user: user, topic: private_topic) }

  shared_examples "action requires login" do |method, url, params = {}|
    it "raises an exception when not logged in" do
      public_send(method, url, **params)
      expect(response.status).to eq(403)
    end
  end

  describe "#revisions" do
    fab!(:post) { Fabricate(:post, version: 2) }
    let(:post_revision) { Fabricate(:post_revision, post: post) }

    it "throws an exception when revision is < 2" do
      get "/posts/#{post.id}/revisions/1.json"
      expect(response.status).to eq(400)
    end

    it "attributes coalesced grace-period edits to the correct editor" do
      SiteSetting.edit_history_visible_to_public = true
      SiteSetting.editing_grace_period = 1.minute
      SiteSetting.editing_grace_period_max_diff = 1000

      edited_post = Fabricate(:post, raw: "Original version")
      first_editor = Fabricate(:user)
      second_editor = Fabricate(:user)
      first_body = "First editor first version"
      coalesced_body = "First editor coalesced version"
      second_body = "Second editor version"

      PostRevisor.new(edited_post).revise!(
        first_editor,
        { raw: first_body },
        revised_at: edited_post.updated_at + 2.minutes,
      )
      edited_post.reload
      PostRevisor.new(edited_post).revise!(
        first_editor,
        { raw: coalesced_body },
        revised_at: edited_post.last_version_at + 1.second,
      )
      edited_post.reload
      PostRevisor.new(edited_post).revise!(
        second_editor,
        { raw: second_body },
        revised_at: edited_post.last_version_at + 2.seconds,
      )
      edited_post.reload

      get "/posts/#{edited_post.id}/revisions/2.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["username"]).to eq(first_editor.username_lower)
      expect(response.parsed_body.dig("body_changes", "side_by_side_markdown")).to eq(
        DiscourseDiff.new("Original version", coalesced_body).side_by_side_markdown,
      )

      get "/posts/#{edited_post.id}/revisions/3.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["username"]).to eq(second_editor.username_lower)
      expect(response.parsed_body.dig("body_changes", "side_by_side_markdown")).to eq(
        DiscourseDiff.new(coalesced_body, second_body).side_by_side_markdown,
      )
    end

    context "when the id is passed as an array" do
      fab!(:accessible_post) { Fabricate(:post, user: moderator) }
      fab!(:inaccessible_post, :private_message_post)
      fab!(:inaccessible_revision) do
        Fabricate(
          :post_revision,
          post: inaccessible_post,
          number: 2,
          modifications: {
            "raw" => ["previous private body", "current private body"],
          },
        )
      end

      before { sign_in(moderator) }

      it "does not return a revision the user cannot see on another post" do
        expect(accessible_post.id).to be < inaccessible_post.id
        expect(moderator.guardian.can_see?(inaccessible_post)).to eq(false)

        previous_raw = inaccessible_revision.modifications["raw"][0]

        get "/posts/#{accessible_post.id}/revisions/2.json",
            params: {
              id: [accessible_post.id, inaccessible_post.id],
            }

        expect(response.status).to eq(404)
        expect(response.body).not_to include(previous_raw)
      end
    end

    context "when a visible revision is adjacent to a hidden revision" do
      fab!(:post_owner, :user)
      fab!(:post_with_following_hidden_revision) do
        Fabricate(:post, user: post_owner, raw: "Initial public version")
      end
      fab!(:post_with_previous_hidden_revision) do
        Fabricate(:post, user: post_owner, raw: "Initial public version")
      end

      before do
        SiteSetting.edit_history_visible_to_public = true
        SiteSetting.editing_grace_period = 0
      end

      it "does not disclose a following hidden revision to non-staff" do
        post_with_following_hidden_revision.revise(post_owner, raw: "Visible version")
        post_with_following_hidden_revision.revise(post_owner, raw: "Following hidden secret")
        hidden_revision = post_with_following_hidden_revision.revisions.find_by(number: 3)
        hidden_revision.hide!

        get "/posts/#{post_with_following_hidden_revision.id}/revisions/2.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["current_hidden"]).to eq(true)
        expect(response.parsed_body["body_changes"]).to eq(nil)
        expect(response.body).not_to include(hidden_revision.modifications["raw"].last)
      end

      it "does not disclose a previous hidden revision to non-staff" do
        post_with_previous_hidden_revision.revise(post_owner, raw: "Previous hidden secret")
        hidden_revision = post_with_previous_hidden_revision.revisions.find_by(number: 2)
        hidden_revision.hide!
        post_with_previous_hidden_revision.revise(post_owner, raw: "Visible version")

        get "/posts/#{post_with_previous_hidden_revision.id}/revisions/3.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["previous_hidden"]).to eq(true)
        expect(response.parsed_body["body_changes"]).to eq(nil)
        expect(response.body).not_to include(hidden_revision.modifications["raw"].last)
      end

      it "does not disclose metadata changes from a previous hidden revision to non-staff" do
        topic = Fabricate(:topic, user: post_owner)
        op = Fabricate(:post, topic: topic, user: post_owner, post_number: 1)
        hidden_parent = Fabricate(:post, topic: topic, user: post_owner, post_number: 2)
        visible_parent = Fabricate(:post, topic: topic, user: post_owner, post_number: 3)
        post =
          Fabricate(
            :post,
            topic: topic,
            user: post_owner,
            post_number: 4,
            raw: "Initial public version",
            reply_to_post_number: op.post_number,
            locale: "en",
            wiki: false,
            post_type: Post.types[:regular],
          )

        post.revise(
          post_owner,
          {
            raw: "Hidden metadata version",
            reply_to_post_number: hidden_parent.post_number,
            wiki: true,
            post_type: Post.types[:whisper],
            locale: "ja",
          },
          skip_validations: true,
        )
        hidden_revision = post.revisions.find_by(number: 2)
        hidden_revision.hide!
        post.revise(
          post_owner,
          {
            raw: "Visible metadata version",
            reply_to_post_number: visible_parent.post_number,
            wiki: false,
            post_type: Post.types[:regular],
            locale: "fr",
          },
          skip_validations: true,
        )

        get "/posts/#{post.id}/revisions/3.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["previous_hidden"]).to eq(true)
        expect(response.parsed_body["body_changes"]).to eq(nil)
        expect(response.parsed_body).not_to have_key("reply_to_post_number_changes")
        expect(response.parsed_body).not_to have_key("wiki_changes")
        expect(response.parsed_body).not_to have_key("post_type_changes")
        expect(response.parsed_body).not_to have_key("locale_changes")
        expect(response.body).not_to include(hidden_revision.modifications["raw"].last)
      end
    end

    context "when diff generation exceeds the comparison budget" do
      let(:diff_error) do
        ONPDiff::DiffLimitExceeded.new(
          comparisons_used: 1,
          comparison_budget: 0,
          left_size: 1,
          right_size: 1,
        )
      end

      before { ONPDiff.any_instance.stubs(:compose).raises(diff_error) }

      it "returns an empty diff and an error flag for a specific revision endpoint" do
        sign_in(admin)
        get "/posts/#{post.id}/revisions/#{post_revision.number}.json"

        expect(response.parsed_body["body_changes"]).to eq(nil)
        expect(response.parsed_body["diff_error"]).to eq(true)
      end

      it "returns an empty diff and an error flag for the latest revision endpoint" do
        sign_in(admin)
        post_revision
        get "/posts/#{post.id}/revisions/latest.json"

        expect(response.parsed_body["body_changes"]).to eq(nil)
        expect(response.parsed_body["diff_error"]).to eq(true)
      end
    end

    context "when edit history is not visible to the public" do
      before { SiteSetting.edit_history_visible_to_public = false }

      it "ensures anonymous cannot see the revisions" do
        get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
        expect(response).to be_forbidden
      end

      it "ensures regular user cannot see the revisions" do
        sign_in(user)
        get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
        expect(response).to be_forbidden
      end

      it "ensures staff can see the revisions" do
        sign_in(admin)
        get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
        expect(response.status).to eq(200)
      end

      it "ensures poster can see the revisions" do
        user = Fabricate(:active_user)
        sign_in(user)

        post = Fabricate(:post, user: user, version: 3)
        pr = Fabricate(:post_revision, user: user, post: post)

        get "/posts/#{pr.post_id}/revisions/#{pr.number}.json"
        expect(response.status).to eq(200)
      end

      it "ensures trust level 4 cannot see the revisions" do
        sign_in(Fabricate(:user, trust_level: 4))
        get "/posts/#{post_revision.post_id}/revisions/#{post_revision.number}.json"
        expect(response.status).to eq(403)
      end

      context "with a category group moderator" do
        fab!(:group)
        fab!(:category_moderator) { Fabricate(:user, groups: [group]) }

        before do
          SiteSetting.enable_category_group_moderation = true
          sign_in(category_moderator)
        end

        it "ensures they can see the revisions in their moderated category" do
          Fabricate(:category_moderation_group, category: post.topic.category, group:)

          get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
          expect(response.status).to eq(200)
        end

        it "ensures they cannot see the revisions in other categories" do
          Fabricate(:category_moderation_group, category: Fabricate(:category), group:)

          get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
          expect(response).to be_forbidden
        end

        it "ensures they cannot see hidden revisions in their moderated category" do
          Fabricate(:category_moderation_group, category: post.topic.category, group:)
          post_revision.update!(hidden: true)

          get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
          expect(response).to be_forbidden
        end
      end
    end

    context "when the history on a specific post is hidden" do
      it "works when hiding a revision" do
        sign_in(admin)

        message =
          MessageBus
            .track_publish("/topic/#{post.topic.id}") do
              put "/posts/#{post_revision.post_id}/revisions/#{post_revision.number}/hide"
            end
            .first

        expect(response.status).to eq(200)
        expect(message.data[:type]).to eq(:revised)
        expect(message.data[:version]).to eq(2)
        expect(post_revision.reload[:hidden]).to eq(true)
      end

      it "works when showing a revision" do
        post_revision.update!(hidden: true)
        sign_in(admin)

        message =
          MessageBus
            .track_publish("/topic/#{post.topic.id}") do
              put "/posts/#{post_revision.post_id}/revisions/#{post_revision.number}/show"
            end
            .first

        expect(response.status).to eq(200)
        expect(message.data[:type]).to eq(:revised)
        expect(message.data[:version]).to eq(2)
        expect(post_revision.reload[:hidden]).to eq(false)
      end
    end

    context "when post is hidden" do
      before do
        post.hidden = true
        post.save
      end

      it "throws an exception for users" do
        sign_in(user)
        get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
        expect(response.status).to eq(404)
      end

      it "works for admins" do
        sign_in(admin)
        get "/posts/#{post.id}/revisions/#{post_revision.number}.json"
        expect(response.status).to eq(200)
      end
    end

    context "when edit history is visible to everyone" do
      before { SiteSetting.edit_history_visible_to_public = true }

      it "ensures anyone can see the revisions" do
        get "/posts/#{post_revision.post_id}/revisions/#{post_revision.number}.json"
        expect(response.status).to eq(200)
      end

      it "does not expose tag names restricted to an inaccessible category" do
        SiteSetting.tagging_enabled = true
        public_tag = Fabricate(:tag, name: "public-revision-tag")
        restricted_tag = Fabricate(:tag, name: "restricted-revision-tag")
        revised_post = Fabricate(:post, version: 2)
        revision =
          Fabricate(
            :post_revision,
            post: revised_post,
            modifications: {
              "tags" => [[public_tag.name], [public_tag.name, restricted_tag.name]],
            },
          )

        revised_post.topic.update!(tags: [public_tag, restricted_tag])
        CategoryTag.create!(
          category: Fabricate(:private_category, group: Group[:staff]),
          tag: restricted_tag,
        )

        [
          "/posts/#{revised_post.id}/revisions/#{revision.number}.json",
          "/posts/#{revised_post.id}/revisions/latest.json",
        ].each do |url|
          get url

          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include(restricted_tag.name)
        end
      end

      it "does not disclose category-restricted tag names to anonymous users" do
        SiteSetting.tagging_enabled = true

        restricted_tag = Fabricate(:tag, name: "classified-tag")
        revision =
          Fabricate(
            :post_revision,
            post: post,
            modifications: {
              "tags" => [[restricted_tag.name], []],
            },
          )
        private_category = Fabricate(:private_category, group: Group[:staff])
        tag_group = Fabricate(:tag_group, tags: [restricted_tag])
        CategoryTagGroup.create!(category: private_category, tag_group: tag_group)

        get "/posts/#{post.id}/revisions/#{revision.number}.json"

        expect(response.status).to eq(200)
        expect(response.body).not_to include(restricted_tag.name)
      end

      it "does not disclose historical tags restricted to inaccessible categories" do
        SiteSetting.tagging_enabled = true

        restricted_tag = Fabricate(:tag, name: "restricted-historical-tag")
        visible_previous_tag = Fabricate(:tag, name: "visible-previous-tag")
        visible_current_tag = Fabricate(:tag, name: "visible-current-tag")
        private_category = Fabricate(:private_category, group: Group[:staff])
        CategoryTag.create!(category: private_category, tag: restricted_tag)
        post.topic.update!(tags: [visible_current_tag])
        revision =
          Fabricate(
            :post_revision,
            post: post,
            modifications: {
              "tags" => [
                [visible_previous_tag.name, restricted_tag.name],
                [visible_current_tag.name],
              ],
            },
          )

        get "/posts/#{post.id}/revisions/#{revision.number}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["tags_changes"]).to eq(
          "previous" => [visible_previous_tag.name],
          "current" => [visible_current_tag.name],
        )
        expect(response.body).not_to include(restricted_tag.name)
      end

      it "omits unseen reply target post numbers" do
        SiteSetting.editing_grace_period = 0
        SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff]

        topic = Fabricate(:topic)
        Fabricate(:post, topic: topic, post_number: 1)
        visible_parent = Fabricate(:post, topic: topic, post_number: 2)
        whisper = Fabricate(:post, topic: topic, post_number: 3, post_type: Post.types[:whisper])
        revised_post =
          Fabricate(
            :post,
            topic: topic,
            post_number: 4,
            reply_to_post_number: visible_parent.post_number,
            reply_to_user_id: visible_parent.user_id,
          )

        sign_in(admin)
        put "/posts/#{revised_post.id}.json",
            params: {
              post: {
                raw: revised_post.raw,
                reply_to_post_number: whisper.post_number,
              },
            }
        expect(response.status).to eq(200)
        delete "/session/#{admin.username}.json"

        revision = revised_post.reload.revisions.last
        get "/posts/#{revised_post.id}/revisions/#{revision.number}.json"

        expect(response.status).to eq(200)
        expect(
          response.parsed_body["reply_to_post_number_changes"]["previous"]["post_number"],
        ).to eq(visible_parent.post_number)
        expect(response.parsed_body["reply_to_post_number_changes"]["current"]).to eq(nil)
      end

      context "when names are disabled" do
        before { SiteSetting.enable_names = false }

        it "does not expose the acting user's name" do
          post_revision.user.update!(name: "Hidden Editor")

          get "/posts/#{post_revision.post_id}/revisions/#{post_revision.number}.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body["acting_user_name"]).to eq(nil)
        end
      end
    end

    context "with deleted post" do
      fab!(:deleted_post) { Fabricate(:post, user: admin, version: 3) }
      fab!(:deleted_post_revision) { Fabricate(:post_revision, user: admin, post: deleted_post) }

      before { deleted_post.trash!(admin) }

      it "also work on deleted post" do
        sign_in(admin)
        get "/posts/#{deleted_post_revision.post_id}/revisions/#{deleted_post_revision.number}.json"
        expect(response.status).to eq(200)
      end
    end

    context "with deleted topic" do
      fab!(:deleted_topic) { Fabricate(:topic, user: admin) }
      fab!(:post) { Fabricate(:post, user: admin, topic: deleted_topic, version: 3) }
      fab!(:post_revision) { Fabricate(:post_revision, user: admin, post: post) }

      before { deleted_topic.trash!(admin) }

      it "also work on deleted topic" do
        sign_in(admin)
        get "/posts/#{post_revision.post_id}/revisions/#{post_revision.number}.json"
        expect(response.status).to eq(200)
      end
    end

    context "with an unlisted revision" do
      fab!(:revised_post) { Fabricate(:post, version: 3) }

      before do
        Fabricate(:post_revision, post: revised_post, number: 2)
        Fabricate(:post_revision, post: revised_post, number: 3, unlisted: true)
      end

      it "steps to it only when unlisted revisions are included" do
        SiteSetting.edit_history_visible_to_public = true

        get "/posts/#{revised_post.id}/revisions/2.json"
        expect(response.parsed_body["next_revision"]).to eq(nil)

        get "/posts/#{revised_post.id}/revisions/2.json", params: { include_unlisted: true }
        expect(response.parsed_body["next_revision"]).to eq(3)
      end

      it "doesn't grant access to edit history that isn't visible" do
        SiteSetting.edit_history_visible_to_public = false
        sign_in(user)

        get "/posts/#{revised_post.id}/revisions/2.json", params: { include_unlisted: true }
        expect(response.status).to eq(403)

        get "/posts/#{revised_post.id}/revisions/latest.json", params: { include_unlisted: true }
        expect(response.status).to eq(403)
      end
    end

    context "with a tagged topic" do
      let(:tag) { Fabricate(:tag) }

      it "returns tagged topic revisions with tagging enabled or disabled" do
        SiteSetting.tagging_enabled = true

        post_revision.post.topic.update(tags: [tag])

        get "/posts/#{post_revision.post_id}/revisions/latest.json"
        expect(response.status).to eq(200)

        SiteSetting.tagging_enabled = false

        get "/posts/#{post_revision.post_id}/revisions/latest.json"
        expect(response.status).to eq(200)
      end
    end
  end

  describe "#latest_revision" do
    fab!(:post_owner, :user)
    fab!(:revised_post) { Fabricate(:post, user: post_owner, raw: "Initial version") }

    before do
      SiteSetting.edit_history_visible_to_public = true
      SiteSetting.editing_grace_period = 0

      revised_post.revise(post_owner, raw: "Listed version")
      revised_post.revise(post_owner, raw: "Unlisted version")
      revised_post.revisions.find_by(number: 3).unlist!
    end

    it "opens the latest listed revision for non-staff" do
      get "/posts/#{revised_post.id}/revisions/latest.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("current_revision" => 2, "next_revision" => nil)
    end

    it "opens the latest revision for non-staff who include unlisted revisions" do
      get "/posts/#{revised_post.id}/revisions/latest.json", params: { include_unlisted: true }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("current_revision" => 3, "unlisted" => true)
    end

    it "opens the latest revision for staff" do
      sign_in(moderator)

      get "/posts/#{revised_post.id}/revisions/latest.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["current_revision"]).to eq(3)
    end

    it "falls back to the latest visible revision when no listed revision is left" do
      revised_post.revisions.find_by(number: 2).unlist!
      revised_post.revisions.find_by(number: 3).hide!

      get "/posts/#{revised_post.id}/revisions/latest.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "current_revision" => 2,
        "last_revision" => 2,
        "unlisted" => true,
      )
    end

    it "opens a loaded revision when the latest listed one is older than the loaded history" do
      (4..102).each do |number|
        Fabricate(:post_revision, post: revised_post, user: post_owner, number:, unlisted: true)
      end

      get "/posts/#{revised_post.id}/revisions/latest.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("current_revision" => 102, "unlisted" => true)
    end
  end

  describe "#hide_revision" do
    fab!(:revised_post) { Fabricate(:post, version: 2, public_version: 2) }
    fab!(:post_revision) { Fabricate(:post_revision, post: revised_post, unlisted: true) }

    it "clears the unlisted flag when hiding an unlisted revision" do
      sign_in(moderator)

      expect { put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/hide" }.to change {
        revised_post.reload.public_version
      }.by(-1)

      expect(response.status).to eq(200)
      expect(post_revision.reload).to have_attributes(hidden: true, unlisted: false)
    end
  end

  describe "#unlist_revision" do
    fab!(:revised_post) { Fabricate(:post, version: 2) }
    fab!(:post_revision) { Fabricate(:post_revision, post: revised_post) }

    it "only allows staff to unlist a revision" do
      put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/unlist"
      expect(response.status).to eq(403)

      sign_in(user)
      put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/unlist"
      expect(response.status).to eq(403)

      expect(post_revision.reload.unlisted).to eq(false)
    end

    it "unlists the revision" do
      sign_in(moderator)

      put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/unlist"

      expect(response.status).to eq(204)
      expect(post_revision.reload.unlisted).to eq(true)
    end

    it "refuses to unlist a hidden revision" do
      post_revision.hide!
      sign_in(moderator)

      put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/unlist"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("cannot_unlist_hidden_revision"),
      )
      expect(post_revision.reload).to have_attributes(hidden: true, unlisted: false)
    end
  end

  describe "#relist_revision" do
    fab!(:revised_post) { Fabricate(:post, version: 2) }
    fab!(:post_revision) { Fabricate(:post_revision, post: revised_post, unlisted: true) }

    it "only allows staff to relist a revision" do
      put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/relist"
      expect(response.status).to eq(403)

      sign_in(user)
      put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/relist"
      expect(response.status).to eq(403)

      expect(post_revision.reload.unlisted).to eq(true)
    end

    it "relists the revision" do
      sign_in(moderator)

      put "/posts/#{revised_post.id}/revisions/#{post_revision.number}/relist"

      expect(response.status).to eq(204)
      expect(post_revision.reload.unlisted).to eq(false)
    end
  end

  describe "#permanently_delete_check" do
    fab!(:post)

    before { SiteSetting.can_permanently_delete = true }

    it "returns 404 for anonymous users" do
      get "/posts/#{post.id}/permanently_delete_check.json"
      expect(response.status).to eq(404)
    end

    it "returns 404 for regular users" do
      sign_in(user)
      get "/posts/#{post.id}/permanently_delete_check.json"
      expect(response.status).to eq(404)
    end

    it "returns 404 for moderators" do
      sign_in(moderator)
      get "/posts/#{post.id}/permanently_delete_check.json"
      expect(response.status).to eq(404)
    end

    context "when logged in as admin" do
      before { sign_in(admin) }

      it "returns can_permanently_delete true when allowed" do
        PostDestroyer.new(Fabricate(:admin), post).destroy

        get "/posts/#{post.id}/permanently_delete_check.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["can_permanently_delete"]).to eq(true)
        expect(json["reason"]).to be_nil
      end

      it "returns the reason when the same admin must wait" do
        freeze_time do
          PostDestroyer.new(admin, post).destroy
          get "/posts/#{post.id}/permanently_delete_check.json"
        end

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["can_permanently_delete"]).to eq(false)
        expect(json["reason"]).to eq(
          I18n.t("post.cannot_permanently_delete.wait_or_different_admin", time_left: "5 minutes"),
        )
      end

      it "returns the reason when topic has undeleted posts" do
        Fabricate(:post, topic: post.topic)
        PostDestroyer.new(Fabricate(:admin), post).destroy

        get "/posts/#{post.id}/permanently_delete_check.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["can_permanently_delete"]).to eq(false)
        expect(json["reason"]).to eq(I18n.t("post.cannot_permanently_delete.many_posts", count: 1))
      end
    end
  end

  describe "#permanently_delete_revisions" do
    before { SiteSetting.can_permanently_delete = true }

    fab!(:post) do
      Fabricate(
        :post,
        user: Fabricate(:user),
        raw: "Lorem ipsum dolor sit amet, cu nam libris tractatos, ancillae senserit ius ex",
      )
    end

    fab!(:post_with_no_revisions) do
      Fabricate(
        :post,
        user: Fabricate(:user),
        raw: "Lorem ipsum dolor sit amet, cu nam libris tractatos, ancillae senserit ius ex",
      )
    end

    fab!(:post_revision) { Fabricate(:post_revision, post: post) }
    fab!(:post_revision_2) { Fabricate(:post_revision, post: post) }

    let(:post_id) { post.id }

    describe "when logged in as a regular user" do
      it "does not delete revisions" do
        sign_in(user)
        delete "/posts/#{post_id}/revisions/permanently_delete.json"
        expect(response).to_not be_successful
      end
    end

    describe "when logged in as staff" do
      before { sign_in(admin) }

      it "fails when post record is not found" do
        delete "/posts/#{post_id + 1}/revisions/permanently_delete.json"
        expect(response).to_not be_successful
      end

      it "fails when no post revisions are found" do
        delete "/posts/#{post_with_no_revisions.id}/revisions/permanently_delete.json"
        expect(response).to_not be_successful
      end

      it "fails when 'can_permanently_delete' setting is false" do
        SiteSetting.can_permanently_delete = false
        delete "/posts/#{post_id}/revisions/permanently_delete.json"
        expect(response).to_not be_successful
      end

      it "permanently deletes revisions from post and adds a staff log" do
        delete "/posts/#{post_id}/revisions/permanently_delete.json"
        expect(response.status).to eq(200)

        # It creates a staff log
        logs =
          UserHistory.find_by(
            action: UserHistory.actions[:permanently_delete_post_revisions],
            acting_user_id: admin.id,
            post_id: post_id,
          )
        expect(logs).to be_present

        # ensure post revisions are deleted
        expect(PostRevision.where(post: post)).to eq([])
      end
    end
  end

  describe "#revert" do
    include_examples "action requires login", :put, "/posts/123/revisions/2/revert.json"

    fab!(:post) do
      Fabricate(
        :post,
        user: Fabricate(:user),
        raw: "Lorem ipsum dolor sit amet, cu nam libris tractatos, ancillae senserit ius ex",
      )
    end
    let(:post_revision) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "raw" => ["this is original post body.", "this is edited post body."],
        },
      )
    end
    let(:blank_post_revision) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "edit_reason" => ["edit reason #1", "edit reason #2"],
        },
      )
    end
    let(:same_post_revision) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "raw" => [
            "Lorem ipsum dolor sit amet, cu nam libris tractatos, ancillae senserit ius ex",
            "this is edited post body.",
          ],
        },
      )
    end
    let(:tag_only_revision) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "tags" => [%w[tag1 tag2], %w[tag2 tag3]],
        },
      )
    end
    let(:text_number_tags) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "tags" => [%w[123 tag1 tag2], %w[456 tag3 tag4]],
        },
      )
    end
    let(:legacy_string_tag_revision) do
      Fabricate(
        :post_revision,
        post: post,
        modifications: {
          "tags" => ["tag1, tag2", "tag2, tag3"],
        },
      )
    end

    let(:post_id) { post.id }
    let(:revision_id) { post_revision.number }

    describe "when logged in as a regular user" do
      it "does not work" do
        sign_in(user)
        put "/posts/#{post_id}/revisions/#{revision_id}/revert.json"
        expect(response).to_not be_successful
      end
    end

    describe "when logged in as staff" do
      before { sign_in(moderator) }

      it "fails when revision is < 2" do
        put "/posts/#{post_id}/revisions/1/revert.json"
        expect(response.status).to eq(400)
      end

      it "fails when post_revision record is not found" do
        put "/posts/#{post_id}/revisions/#{revision_id + 1}/revert.json"
        expect(response).to_not be_successful
      end

      it "fails when post record is not found" do
        put "/posts/#{post_id + 1}/revisions/#{revision_id}/revert.json"
        expect(response).to_not be_successful
      end

      it "fails when revision is blank" do
        put "/posts/#{post_id}/revisions/#{blank_post_revision.number}/revert.json"
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("revert_version_same"))
      end

      it "fails when revised version is same as current version" do
        put "/posts/#{post_id}/revisions/#{same_post_revision.number}/revert.json"
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("revert_version_same"))
      end

      it "works!" do
        put "/posts/#{post_id}/revisions/#{revision_id}/revert.json"
        expect(response.status).to eq(200)
      end

      it "supports reverting posts in deleted topics" do
        first_post = post.topic.ordered_posts.first
        PostDestroyer.new(moderator, first_post).destroy

        put "/posts/#{post_id}/revisions/#{revision_id}/revert.json"
        expect(response.status).to eq(200)
      end

      it "supports reverting tag-only revisions" do
        post.topic.tags = Tag.where(name: %w[tag2 tag3])

        put "/posts/#{post_id}/revisions/#{tag_only_revision.number}/revert.json"
        expect(response.status).to eq(200)

        post.topic.reload
        expect(post.topic.tags.pluck(:name).sort).to eq(%w[tag1 tag2])
      end

      it "supports reverting text and number tags" do
        post.topic.tags = Tag.where(name: %w[456 tag3 tag4])

        put "/posts/#{post_id}/revisions/#{text_number_tags.number}/revert.json"
        expect(response.status).to eq(200)

        post.topic.reload
        expect(post.topic.tags.pluck(:name).sort).to eq(%w[123 tag1 tag2])
      end

      it "supports reverting legacy string-format tags" do
        post.topic.tags = Tag.where(name: ["tag2, tag3"])

        put "/posts/#{post_id}/revisions/#{legacy_string_tag_revision.number}/revert.json"
        expect(response.status).to eq(200)

        post.topic.reload
        expect(post.topic.tags.pluck(:name).sort).to eq(%w[tag1 tag2])
      end

      it "supports reverting reply-target-only revisions" do
        earlier_post = Fabricate(:post, topic: post.topic, post_number: post.post_number - 1)
        post.update!(reply_to_post_number: nil)

        reply_to_revision =
          Fabricate(
            :post_revision,
            post: post,
            modifications: {
              "reply_to_post_number" => [earlier_post.post_number, nil],
            },
          )

        put "/posts/#{post_id}/revisions/#{reply_to_revision.number}/revert.json"

        expect(response.status).to eq(200)
        expect(post.reload.reply_to_post_number).to eq(earlier_post.post_number)
      end
    end

    context "when the id is passed as an array" do
      fab!(:accessible_post) { Fabricate(:post, user: moderator) }
      fab!(:inaccessible_post, :private_message_post)
      fab!(:inaccessible_revision) do
        Fabricate(
          :post_revision,
          post: inaccessible_post,
          number: 2,
          modifications: {
            "raw" => ["previous private body", "current private body"],
          },
        )
      end

      before { sign_in(moderator) }

      it "does not revert using a revision the user cannot see on another post" do
        expect(accessible_post.id).to be < inaccessible_post.id
        expect(moderator.guardian.can_see?(inaccessible_post)).to eq(false)

        previous_raw = inaccessible_revision.modifications["raw"][0]

        put "/posts/#{accessible_post.id}/revisions/2/revert.json",
            params: {
              id: [accessible_post.id, inaccessible_post.id],
            }

        expect(response.status).to eq(404)
        expect(response.body).not_to include(previous_raw)
        expect(accessible_post.reload.raw).not_to include(previous_raw)
      end
    end
  end

  describe "#expand_embed" do
    before { sign_in(user) }

    fab!(:post)

    it "raises an error when you can't see the post" do
      post = Fabricate(:private_message_post)
      get "/posts/#{post.id}/expand-embed.json"
      expect(response).not_to be_successful
    end

    it "retrieves the body when you can see the post" do
      TopicEmbed.expects(:expanded_for).with(post).returns("full content")
      get "/posts/#{post.id}/expand-embed.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["cooked"]).to eq("full content")
    end
  end

  describe "#deleted_posts" do
    include_examples "action requires login", :get, "/posts/system/deleted.json"

    describe "when logged in" do
      it "raises an error if the user doesn't have permission to see the deleted posts" do
        sign_in(user)
        get "/posts/system/deleted.json"
        expect(response).to be_forbidden
      end

      describe "when limit params is invalid" do
        before { sign_in(moderator) }

        include_examples "invalid limit params",
                         "/posts/system/deleted.json",
                         described_class::DELETED_POSTS_MAX_LIMIT
      end

      it "can see the deleted posts when authorized" do
        sign_in(moderator)
        get "/posts/system/deleted.json"
        expect(response.status).to eq(200)
      end

      it "does not raise if topic has been permanently deleted" do
        post = Fabricate(:post, user: admin)
        PostDestroyer.new(admin, post).destroy
        post.update!(topic_id: -1000)

        sign_in(admin)
        get "/posts/#{admin.username}/deleted.json"
        expect(response.status).to eq(200)
      end

      it "excludes shared drafts from the deleted-post feed for moderators without draft access" do
        shared_draft = Fabricate(:shared_draft)
        denied_post = Fabricate(:post, user: user, topic: shared_draft.topic)
        visible_post = Fabricate(:post, user: user)
        denied_post.trash!(admin)
        visible_post.trash!(admin)
        SiteSetting.shared_drafts_allowed_groups = Group::AUTO_GROUPS[:admins].to_s
        sign_in(moderator)
        get "/posts/#{user.username}/deleted.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body.pluck("id")).to contain_exactly(visible_post.id)
      end

      it "doesn't return secured categories for moderators if they don't have access" do
        Fabricate(:moderator)

        group = Fabricate(:group)
        group.add_owner(user)

        secured_category = Fabricate(:private_category, group: group)
        secured_post = create_post(user: user, category: secured_category)
        PostDestroyer.new(admin, secured_post).destroy

        sign_in(moderator)
        get "/posts/#{user.username}/deleted.json"
        expect(response.status).to eq(200)

        data = response.parsed_body
        expect(data.length).to eq(0)
      end

      it "doesn't return PMs for moderators" do
        Fabricate(:moderator)

        pm_post =
          create_post(user: user, archetype: "private_message", target_usernames: [admin.username])
        PostDestroyer.new(admin, pm_post).destroy

        sign_in(moderator)
        get "/posts/#{user.username}/deleted.json"
        expect(response.status).to eq(200)

        data = response.parsed_body
        expect(data.length).to eq(0)
      end

      it "doesn't return whispers for moderators outside whispers_allowed_groups" do
        whisperers = Fabricate(:group)
        whisperers.add(user)
        SiteSetting.whispers_allowed_groups = whisperers.id.to_s

        Fabricate(:post, topic: topic)
        whisper = Fabricate(:post, topic: topic, user: user, post_type: Post.types[:whisper])
        reply = Fabricate(:post, topic: topic, user: user)
        PostDestroyer.new(admin, whisper).destroy
        PostDestroyer.new(admin, reply).destroy

        sign_in(moderator)
        get "/posts/#{user.username}/deleted.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |deleted_post| deleted_post["id"] }).to contain_exactly(
          reply.id,
        )
      end

      it "returns whispers for moderators in whispers_allowed_groups" do
        SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s

        Fabricate(:post, topic: topic)
        whisper = Fabricate(:post, topic: topic, user: user, post_type: Post.types[:whisper])
        PostDestroyer.new(admin, whisper).destroy

        sign_in(moderator)
        get "/posts/#{user.username}/deleted.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.map { |deleted_post| deleted_post["id"] }).to contain_exactly(
          whisper.id,
        )
      end

      it "returns PMs for admins who are also moderators" do
        admin.update!(moderator: true)

        pm_post = Fabricate(:private_message_post)
        PostDestroyer.new(admin, pm_post).destroy

        sign_in(admin)

        get "/posts/#{pm_post.user.username}/deleted.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body.size).to eq(1)
        expect(response.parsed_body.first["id"]).to eq(pm_post.id)
      end

      it "only shows posts deleted by other users" do
        create_post(user: user)
        post_deleted_by_user = create_post(user: user)
        post_deleted_by_admin = create_post(user: user)

        PostDestroyer.new(user, post_deleted_by_user).destroy
        PostDestroyer.new(admin, post_deleted_by_admin).destroy

        sign_in(admin)
        get "/posts/#{user.username}/deleted.json"
        expect(response.status).to eq(200)

        data = response.parsed_body
        expect(data.length).to eq(1)
        expect(data[0]["id"]).to eq(post_deleted_by_admin.id)
        expect(data[0]["deleted_by"]["id"]).to eq(admin.id)
      end

      it "denies access to non-staff users in delete_all_posts_and_topics_allowed_groups" do
        group = Fabricate(:group)
        non_staff_user = Fabricate(:user, refresh_auto_groups: true)
        group.add(non_staff_user)
        SiteSetting.delete_all_posts_and_topics_allowed_groups = "1|2|#{group.id}"

        sign_in(non_staff_user)
        get "/posts/#{user.username}/deleted.json"
        expect(response).to be_forbidden
      end
    end
  end

  describe "#markdown_id" do
    it "can be viewed by anonymous" do
      post = Fabricate(:post, raw: "123456789")
      get "/posts/#{post.id}/raw.json"
      expect(response.status).to eq(200)
      expect(response.body).to eq("123456789")
    end

    it "renders a 404 page" do
      get "/posts/0/raw"
      expect(response.status).to eq(404)
      expect(response.body).to include(I18n.t("page_not_found.title"))
    end
  end

  describe "#markdown_num" do
    it "can be viewed by anonymous" do
      topic = Fabricate(:topic)
      post = Fabricate(:post, topic: topic, post_number: 1, raw: "123456789")
      post.save
      get "/raw/#{topic.id}/1.json"
      expect(response.status).to eq(200)
      expect(response.body).to eq("123456789")
    end

    it "can show whole topics" do
      topic = Fabricate(:topic)
      post = Fabricate(:post, topic: topic, post_number: 1, raw: "123456789")
      _post_2 = Fabricate(:post, topic: topic, post_number: 2, raw: "abcdefghij")
      post.save
      get "/raw/#{topic.id}"
      expect(response.status).to eq(200)
      expect(response.body).to include("123456789", "abcdefghij")
    end

    context "with a hidden post revision" do
      before do
        SiteSetting.edit_history_visible_to_public = true
        SiteSetting.editing_grace_period = 0
      end

      it "prevents anonymous access while allowing staff to fetch a visible raw revision after a hidden revision" do
        post = Fabricate(:post, raw: "Initial public version")
        hidden_raw = "moderator-redacted secret"
        visible_raw = "Visible version"
        post.revise(post.user, raw: hidden_raw)
        hidden_revision = post.revisions.find_by(number: 2)
        hidden_revision.hide!
        post.revise(post.user, raw: visible_raw)

        get "/raw/#{post.topic_id}/#{post.post_number}", params: { revision: 3 }

        aggregate_failures do
          expect(response).to be_forbidden
          expect(response.body).not_to include(hidden_raw)
        end

        sign_in(moderator)
        get "/raw/#{post.topic_id}/#{post.post_number}", params: { revision: 3 }

        aggregate_failures do
          expect(response).to have_http_status(:ok)
          expect(response.body).to eq(visible_raw)
        end
      end

      it "prevents anonymous access to the revision preceding a hidden revision" do
        post = Fabricate(:post, raw: "Initial public version")
        post.revise(post.user, raw: "moderator-redacted secret")
        post.revise(post.user, raw: "Visible version")
        post.revisions.find_by(number: 3).hide!

        get "/raw/#{post.topic_id}/#{post.post_number}", params: { revision: 2 }

        expect(response).to be_forbidden
      end
    end

    context "with a hidden post" do
      fab!(:topic)
      fab!(:visible_post) do
        Fabricate(:post, topic: topic, post_number: 1, raw: "visible post content")
      end
      fab!(:hidden_post) do
        Fabricate(:post, topic: topic, post_number: 2, raw: "hidden post content", hidden: true)
      end
      fab!(:post_author) { hidden_post.user }

      before { SiteSetting.hidden_post_visible_groups = Group::AUTO_GROUPS[:trust_level_4] }

      context "when fetching a single hidden post" do
        context "when logged out" do
          it "returns not found" do
            get "/raw/#{topic.id}/#{hidden_post.post_number}"
            expect(response).to have_http_status(:not_found)
          end
        end

        context "when logged in as a regular user" do
          before { sign_in(user) }

          it "returns not found" do
            get "/raw/#{topic.id}/#{hidden_post.post_number}"
            expect(response).to have_http_status(:not_found)
          end
        end

        context "when logged in as the post author" do
          before { sign_in(post_author) }

          it "returns the hidden post content" do
            get "/raw/#{topic.id}/#{hidden_post.post_number}"
            expect(response.body).to eq("hidden post content")
          end
        end

        context "when logged in as a moderator" do
          before { sign_in(moderator) }

          it "returns the hidden post content" do
            get "/raw/#{topic.id}/#{hidden_post.post_number}"
            expect(response.body).to eq("hidden post content")
          end
        end
      end

      context "when fetching the whole topic" do
        context "when logged out" do
          it "excludes hidden post content" do
            get "/raw/#{topic.id}"
            expect(response.body).to include("visible post content").and exclude(
                    "hidden post content",
                  )
          end
        end

        context "when logged in as a regular user" do
          before { sign_in(user) }

          it "excludes hidden post content" do
            get "/raw/#{topic.id}"
            expect(response.body).to include("visible post content").and exclude(
                    "hidden post content",
                  )
          end
        end

        context "when logged in as the post author" do
          before { sign_in(post_author) }

          it "includes hidden post content" do
            get "/raw/#{topic.id}"
            expect(response.body).to include("visible post content", "hidden post content")
          end
        end

        context "when logged in as a moderator" do
          before { sign_in(moderator) }

          it "includes hidden post content" do
            get "/raw/#{topic.id}"
            expect(response.body).to include("visible post content", "hidden post content")
          end
        end
      end
    end
  end

  describe "noindex on raw post text" do
    fab!(:unlisted_topic) { Fabricate(:topic, visible: false) }
    fab!(:unlisted_post) { Fabricate(:post, topic: unlisted_topic, raw: "unlisted body") }
    fab!(:listed_post) { Fabricate(:post, topic: topic, raw: "listed body") }

    before do
      SiteSetting.edit_history_visible_to_public = true
      SiteSetting.editing_grace_period = 0
      unlisted_post.revise(unlisted_post.user, raw: "unlisted body, edited")
      listed_post.revise(listed_post.user, raw: "listed body, edited")
    end

    def raw_paths(post)
      [
        "/raw/#{post.topic_id}",
        "/raw/#{post.topic_id}/#{post.post_number}",
        "/raw/#{post.topic_id}/#{post.post_number}?revision=2",
        "/posts/#{post.id}/raw",
      ]
    end

    it "follows the topic's noindex decision, as the topic page does" do
      raw_paths(unlisted_post).each do |path|
        get path

        expect(response).to have_http_status(:ok), path
        expect(response.headers["X-Robots-Tag"]).to eq("noindex"), path
      end

      raw_paths(listed_post).each do |path|
        get path

        expect(response).to have_http_status(:ok), path
        expect(response.headers["X-Robots-Tag"]).to be_nil, path
      end
    end

    context "with a topic_noindex modifier" do
      let(:plugin) { Plugin::Instance.new }
      let(:modifier) do
        Proc.new { |noindex, modifier_topic| noindex || modifier_topic.id == topic.id }
      end

      before { DiscoursePluginRegistry.register_modifier(plugin, :topic_noindex, &modifier) }
      after { DiscoursePluginRegistry.unregister_modifier(plugin, :topic_noindex, &modifier) }

      it "keeps the raw text of a listed topic out of search engines too" do
        raw_paths(listed_post).each do |path|
          get path

          expect(response).to have_http_status(:ok), path
          expect(response.headers["X-Robots-Tag"]).to eq("noindex"), path
        end
      end
    end
  end

  describe "#short_link" do
    fab!(:topic)
    fab!(:post) { Fabricate(:post, topic: topic) }

    it "redirects to the topic" do
      get "/p/#{post.id}.json"
      expect(response).to be_redirect
    end

    it "returns a 403 when access is denied for JSON format" do
      post = Fabricate(:private_message_post)
      get "/p/#{post.id}.json"
      expect(response).to be_forbidden
    end

    it "returns a 403 when access is denied for HTML format" do
      post = Fabricate(:private_message_post)
      get "/p/#{post.id}"
      expect(response).to be_forbidden
      expect(response.body).to have_tag("body.no-ember")
    end

    it "renders a 404 page" do
      get "/p/0"
      expect(response.status).to eq(404)
      expect(response.body).to include(I18n.t("page_not_found.title"))
    end
  end

  describe "#user_posts_feed" do
    before { user.user_stat.update!(post_count: 1) }

    it "returns public posts rss feed" do
      public_post
      private_post

      get "/u/#{user.username}/activity.rss"

      expect(response.status).to eq(200)

      body = response.body

      expect(body).to_not include(private_post.url)
      expect(body).to include(public_post.url)
    end

    it "doesn't include posts from hidden topics" do
      public_post.topic.update!(visible: false)

      get "/u/#{user.username}/activity.rss"

      expect(response.status).to eq(200)

      body = response.body
      expect(body).not_to include(public_post.url)
    end

    it "excludes small actions" do
      small_action = Fabricate(:small_action, user: user)

      get "/u/#{user.username}/activity.rss"

      expect(response.status).to eq(200)

      body = response.body

      expect(body).not_to include(small_action.canonical_url)
    end

    it "returns public posts as JSON" do
      public_post
      private_post

      get "/u/#{user.username}/activity.json"

      expect(response.status).to eq(200)

      body = response.body

      expect(body).to_not include(private_post.topic.slug)
      expect(body).to include(public_post.topic.slug)
    end

    it "does not disclose a user's posts when public profiles are hidden" do
      public_post
      SiteSetting.hide_user_profiles_from_public = true

      %w[rss json].each do |format|
        get "/u/#{user.username}/activity.#{format}"

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include(public_post.raw)
      end
    end

    it "excludes ignored users' likes from JSON like counts" do
      viewer = Fabricate(:user, refresh_auto_groups: true)
      ignored_liker = Fabricate(:user, refresh_auto_groups: true)
      regular_liker = Fabricate(:user, refresh_auto_groups: true)
      PostActionCreator.like(ignored_liker, public_post)
      PostActionCreator.like(regular_liker, public_post)
      Fabricate(:ignored_user, user: viewer, ignored_user: ignored_liker)
      sign_in(viewer)

      get "/u/#{user.username}/activity.json"

      post_json = response.parsed_body.find { |post| post["id"] == public_post.id }
      like_summary =
        post_json["actions_summary"].find { |action| action["id"] == PostActionType.types[:like] }
      expect(like_summary["count"]).to eq(1)
    end

    it "returns 404 if `hide_profile` user option is checked" do
      user.user_option.update_columns(hide_profile: true)

      get "/u/#{user.username}/activity.rss"
      expect(response.status).to eq(404)

      get "/u/#{user.username}/activity.json"
      expect(response.status).to eq(404)
    end

    it "succeeds when `allow_users_to_hide_profile` is false" do
      user.user_option.update_columns(hide_profile: true)
      SiteSetting.allow_users_to_hide_profile = false

      get "/u/#{user.username}/activity.rss"
      expect(response.status).to eq(200)

      get "/u/#{user.username}/activity.json"
      expect(response.status).to eq(200)
    end
  end

  describe "#latest" do
    it "returns the translated excerpt" do
      viewer = Fabricate(:user, locale: "ja")
      SiteSetting.content_localization_enabled = true
      post = Fabricate(:post, raw: "Original post body", locale: "en")
      Fabricate(:post_localization, post: post, locale: "ja", cooked: "<p>翻訳された本文</p>")

      sign_in(viewer)
      get "/posts.json"

      expect(response.parsed_body["latest_posts"].first["excerpt"]).to eq("翻訳された本文")
    end

    def replies_to_whispered_parent(count)
      topic = Fabricate(:post).topic
      parent = Fabricate(:post, topic: topic)
      replies =
        Array.new(count) do
          Fabricate(
            :post,
            topic: topic,
            reply_to_post_number: parent.post_number,
            reply_to_user_id: parent.user_id,
          )
        end
      parent.revise(admin, post_type: Post.types[:whisper])
      replies
    end

    it "omits reply-to details for whisper parents with the same number of parent lookups for one or many replies" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      replies = replies_to_whispered_parent(1)
      sign_in(user)
      get "/posts.json"

      parent_lookups_for_one = track_sql_queries { get "/posts.json" }.grep(/parents\.post_type/)
      replies += replies_to_whispered_parent(3)
      parent_lookups_for_many = track_sql_queries { get "/posts.json" }.grep(/parents\.post_type/)

      replies_json =
        response.parsed_body["latest_posts"].select do |post_json|
          replies.map(&:id).include?(post_json["id"])
        end
      expect(replies_json.size).to eq(4)
      expect(replies_json.flat_map(&:keys)).not_to include("reply_to_user", "reply_to_post_number")
      expect(parent_lookups_for_many.count).to eq(parent_lookups_for_one.count)
    end

    context "with private posts" do
      describe "when not logged in" do
        it "returns 404 and the private posts login form" do
          Fabricate(:post)

          get "/private-posts.rss"

          expect(response.status).to eq(404)

          expect(response.body).to have_tag("input", with: { value: "private_posts" })
        end
      end

      it "returns private posts rss feed" do
        sign_in(admin)

        public_post
        private_post
        get "/private-posts.rss"

        expect(response.status).to eq(200)

        body = response.body

        expect(body).to include(private_post.url)
        expect(body).to_not include(public_post.url)
      end

      it "properly secures private posts" do
        sign_in(user)

        private_post

        pm = Fabricate(:private_message_topic, recipient: user)
        post_id = Fabricate(:post, topic: pm).id

        get "/private-posts.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        post_ids = json["private_posts"].map { |p| p["id"] }

        expect(post_ids).to eq([post_id])
      end

      it "does not include whisper posts for non-whisperer users" do
        sign_in(user)

        pm = Fabricate(:private_message_topic, recipient: user)
        regular_post = Fabricate(:post, topic: pm)
        whisper_post = Fabricate(:post, topic: pm, post_type: Post.types[:whisper])

        get "/private-posts.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        post_ids = json["private_posts"].map { |p| p["id"] }

        expect(post_ids).to include(regular_post.id)
        expect(post_ids).to_not include(whisper_post.id)
      end

      it "does not disclose another participant's hidden private post" do
        other_user = Fabricate(:user)
        pm = Fabricate(:private_message_topic, user: other_user, recipient: user)
        visible_post = Fabricate(:post, topic: pm, user: other_user, raw: "visible private message")
        hidden_post =
          Fabricate(:post, topic: pm, user: other_user, hidden: true, raw: "hidden private message")

        expect(user.guardian.can_see_post?(hidden_post)).to be_falsey

        sign_in(user)

        get "/private-posts.json"

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(visible_post.raw)
        expect(response.body).not_to include(hidden_post.raw)

        get "/private-posts.rss"

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(visible_post.raw)
        expect(response.body).not_to include(hidden_post.raw)
      end

      it "returns private posts for json" do
        sign_in(admin)

        public_post
        private_post
        get "/private-posts.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        post_ids = json["private_posts"].map { |p| p["id"] }

        expect(post_ids).to include private_post.id
        expect(post_ids).to_not include public_post.id
      end
    end

    context "with public posts" do
      it "caches paginated results for anonymous users" do
        public_post
        global_setting :anon_cache_store_threshold, 1
        Middleware::AnonymousCache.enable_anon_cache
        Middleware::AnonymousCache.clear_all_cache!

        get "/posts.json", params: { before: public_post.id + 1 }
        expect(response.headers["X-Discourse-Cached"]).to eq("store")

        get "/posts.json", params: { before: public_post.id + 1 }
        expect(response.headers["X-Discourse-Cached"]).to eq("true")
      end

      it "returns public posts with topic rss feed" do
        public_post
        private_post

        get "/posts.rss"

        expect(response.status).to eq(200)

        body = response.body

        # we cache in redis, in rare cases this can cause a flaky test
        PostsHelper.clear_canonical_cache!(public_post)

        expect(body).to include(public_post.canonical_url)
        expect(body).to_not include(private_post.url)
      end

      it "doesn't include posts from secured categories you have no access to" do
        public_post
        private_post

        category = Fabricate(:category, read_restricted: true)
        topic = Fabricate(:topic, category: category)
        secure_post = Fabricate(:post, topic: topic)

        get "/posts.json"

        expect(response.status).to eq(200)

        body = response.parsed_body
        ids = body["latest_posts"].map { |p| p["id"] }

        expect(ids).not_to include secure_post.id
      end

      it "doesn't include posts from hidden topics" do
        public_post.topic.update!(visible: false)

        get "/posts.rss"

        expect(response.status).to eq(200)

        body = response.body

        # we cache in redis, in rare cases this can cause a flaky test
        PostsHelper.clear_canonical_cache!(public_post)

        expect(body).not_to include(public_post.canonical_url)
      end

      it "excludes small actions" do
        small_action = Fabricate(:small_action)

        get "/posts.rss"

        expect(response.status).to eq(200)

        body = response.body

        expect(body).not_to include(small_action.canonical_url)
      end

      it "returns public posts with topic for json" do
        topicless_post.update topic_id: -100

        public_post
        private_post
        topicless_post

        get "/posts.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        post_ids = json["latest_posts"].map { |p| p["id"] }

        expect(post_ids).to include public_post.id
        expect(post_ids).to_not include private_post.id
        expect(post_ids).to_not include topicless_post.id
      end

      it "excludes ignored users' likes from json like counts" do
        viewer = Fabricate(:user, refresh_auto_groups: true)
        ignored_liker = Fabricate(:user, refresh_auto_groups: true)
        regular_liker = Fabricate(:user, refresh_auto_groups: true)
        PostActionCreator.like(ignored_liker, public_post)
        PostActionCreator.like(regular_liker, public_post)
        Fabricate(:ignored_user, user: viewer, ignored_user: ignored_liker)
        sign_in(viewer)

        get "/posts.json"

        post_json =
          response.parsed_body["latest_posts"].find { |post| post["id"] == public_post.id }
        like_summary =
          post_json["actions_summary"].find { |action| action["id"] == PostActionType.types[:like] }
        expect(like_summary["count"]).to eq(1)
      end
    end
  end

  describe "#cooked" do
    it "returns the cooked content" do
      post = Fabricate(:post, cooked: "WAt")
      get "/posts/#{post.id}/cooked.json"

      expect(response.status).to eq(200)
      json = response.parsed_body

      expect(json).to be_present
      expect(json["cooked"]).to eq("WAt")
    end
  end

  describe "#raw_email" do
    include_examples "action requires login", :get, "/posts/2/raw-email.json"

    describe "when logged in" do
      let(:post) do
        Fabricate(
          :post,
          deleted_at: 2.hours.ago,
          user: Fabricate(:user),
          raw_email: "email_content",
        )
      end

      it "returns 403 when trying to view raw as user that created the post" do
        sign_in(post.user)

        get "/posts/#{post.id}/raw-email.json"
        expect(response.status).to eq(403)
      end

      it "returns 403 when trying to view raw email as a normal user" do
        sign_in(user)

        get "/posts/#{post.id}/raw-email.json"
        expect(response.status).to eq(403)
      end

      it "blocks raw email for unseen private messages" do
        raw_email = "From: sender@example.com\nTo: recipient@example.com\n\nsecret body"
        private_message_post =
          Fabricate(
            :private_message_post,
            user: user,
            recipient: Fabricate(:user),
            raw_email: raw_email,
          )
        sign_in(moderator)

        get "/posts/#{private_message_post.id}/raw-email.json"

        expect(response.status).to eq(403)
        expect(response.body).not_to include(raw_email)
      end

      it "blocks deleted raw email for allowed non-staff users" do
        sign_in(user)
        SiteSetting.view_raw_email_allowed_groups = "trust_level_0"

        get "/posts/#{post.id}/raw-email.json"

        expect(response.status).to eq(403)
        expect(response.body).not_to include(post.raw_email)
      end

      it "can view raw email if the user is in the allowed group" do
        allowed_post = Fabricate(:post, user: Fabricate(:user), raw_email: "email_content")
        sign_in(user)
        SiteSetting.view_raw_email_allowed_groups = "trust_level_0"

        get "/posts/#{allowed_post.id}/raw-email.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["raw_email"]).to eq("email_content")
      end

      it "can view raw email" do
        sign_in(moderator)

        get "/posts/#{post.id}/raw-email.json"
        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["raw_email"]).to eq("email_content")
      end
    end
  end

  describe "#raw_email_preview" do
    let(:html) { "<p>Received by email.</p>" }
    let(:raw) { "Content-Type: text/html; charset=UTF-8\r\n\r\n#{html}" }

    it "serves the decoded HTML as an isolated printable document" do
      post = Fabricate(:post, raw_email: raw)
      sign_in(moderator)

      get "/posts/#{post.id}/raw-email/preview"

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/html")
      expect(Nokogiri::HTML5.parse(response.body).at_css("body[tabindex='0'] p").text).to eq(
        "Received by email.",
      )
      expect(response.headers["Content-Security-Policy"].split("; ")).to include(
        "sandbox allow-modals",
        "default-src 'none'",
        "img-src data:",
        "style-src 'unsafe-inline'",
        "frame-ancestors 'self'",
      )
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
      expect(response.headers["X-DNS-Prefetch-Control"]).to eq("off")
    end

    it "returns 404 for an email without an HTML part" do
      post = Fabricate(:post, raw_email: "Content-Type: text/plain\r\n\r\nPlain text only")
      sign_in(moderator)

      get "/posts/#{post.id}/raw-email/preview"

      expect(response).to have_http_status(:not_found)
    end

    it "expands embedded images only in the HTML preview and preserves the source for download" do
      image = file_from_fixtures("smallest.png", "images").read
      mail = Mail.new
      mail.attachments.inline["map.png"] = {
        content: image,
        mime_type: "image/png",
        content_id: "map@example.test",
      }
      mail.html_part =
        Mail::Part.new(
          content_type: "text/html",
          body: '<img src="CID:map%40example.test"><img src="cid:missing">',
        )
      post = Fabricate(:post, raw_email: mail.encoded)
      sign_in(moderator)

      get "/posts/#{post.id}/raw-email.json"
      expect(response).to have_http_status(:ok)
      json = response.parsed_body
      expect(json["raw_email"]).to eq(post.raw_email)
      expect(json["html_part"]).to eq(mail.html_part.decoded)

      get "/posts/#{post.id}/raw-email/preview"
      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML5.parse(response.body).css("img").pluck("src")).to eq(
        ["data:image/png;base64,#{Base64.strict_encode64(image)}", "cid:missing"],
      )
    end

    it "requires permission to view raw email" do
      post = Fabricate(:post, raw_email: raw)
      sign_in(user)

      get "/posts/#{post.id}/raw-email/preview"

      expect(response).to have_http_status(:forbidden)
      expect(response.body).not_to include(html)
    end

    it "requires access to the post even when the viewer can read raw emails" do
      post =
        Fabricate(:private_message_post, user: user, recipient: Fabricate(:user), raw_email: raw)
      sign_in(moderator)

      get "/posts/#{post.id}/raw-email/preview"

      expect(response).to have_http_status(:forbidden)
      expect(response.body).not_to include(html)
    end
  end

  describe "#locked" do
    before { sign_in(moderator) }

    it "can lock and unlock the post" do
      put "/posts/#{public_post.id}/locked.json", params: { locked: "true" }
      expect(response.status).to eq(200)
      public_post.reload
      expect(public_post).to be_locked

      put "/posts/#{public_post.id}/locked.json", params: { locked: "false" }
      expect(response.status).to eq(200)
      public_post.reload
      expect(public_post).not_to be_locked
    end
  end

  describe "#notice" do
    it "can create and remove notices as a moderator" do
      sign_in(moderator)

      raw_notice = "Hello *world*!\n\nhttps://github.com/discourse/discourse"
      put "/posts/#{public_post.id}/notice.json", params: { notice: raw_notice }

      expect(response.status).to eq(200)
      expect(public_post.reload.custom_fields[Post::NOTICE]).to eq(
        "type" => Post.notices[:custom],
        "raw" => raw_notice,
        "cooked" => PrettyText.cook(raw_notice, features: { onebox: false }),
        "created_by_user_id" => moderator.id,
      )
      expect(UserHistory.where(action: UserHistory.actions[:post_staff_note_create]).count).to eq(1)

      put "/posts/#{public_post.id}/notice.json", params: { notice: nil }

      expect(response.status).to eq(200)
      expect(public_post.reload.custom_fields[Post::NOTICE]).to eq(nil)
      expect(UserHistory.where(action: UserHistory.actions[:post_staff_note_destroy]).count).to eq(
        1,
      )
    end

    describe "group moderators" do
      fab!(:group_user)
      let(:user) { group_user.user }
      let(:group) { group_user.group }

      before do
        SiteSetting.enable_category_group_moderation = true
        Fabricate(:category_moderation_group, category: topic.category, group:)

        sign_in(user)
      end

      it "can create and remove notices as a group moderator" do
        raw_notice = "Hello *world*!\n\nhttps://github.com/discourse/discourse"
        put "/posts/#{public_post.id}/notice.json", params: { notice: raw_notice }

        expect(response.status).to eq(200)
        expect(public_post.reload.custom_fields[Post::NOTICE]).to eq(
          "type" => Post.notices[:custom],
          "raw" => raw_notice,
          "cooked" => PrettyText.cook(raw_notice, features: { onebox: false }),
          "created_by_user_id" => user.id,
        )

        put "/posts/#{public_post.id}/notice.json", params: { notice: nil }

        expect(response.status).to eq(200)
        expect(public_post.reload.custom_fields[Post::NOTICE]).to eq(nil)
      end

      it "prevents a group moderator from altering notes outside of their category" do
        topic.category.category_moderation_groups.where(group:).delete_all

        put "/posts/#{public_post.id}/notice.json", params: { notice: "Hello" }

        expect(response.status).to eq(404)
      end

      it "prevents a normal user from altering notes" do
        group_user.destroy!
        put "/posts/#{public_post.id}/notice.json", params: { notice: "Hello" }

        expect(response.status).to eq(404)
      end
    end
  end

  describe "#pending" do
    subject(:request) { get "/posts/#{user.username}/pending.json" }

    context "when user is not logged in" do
      it_behaves_like "action requires login", :get, "/posts/system/pending.json"
    end

    context "when user is logged in" do
      let(:pending_posts) { response.parsed_body["pending_posts"] }

      before { sign_in(current_user) }

      context "when current user is the same as user" do
        let(:current_user) { user }

        context "when there are existing pending posts" do
          let!(:owner_pending_posts) do
            Fabricate.times(2, :reviewable_queued_post, target_created_by: user)
          end
          let!(:other_pending_post) { Fabricate(:reviewable_queued_post) }
          let(:expected_keys) do
            %w[
              avatar_template
              category_id
              created_at
              created_by_id
              name
              raw_text
              title
              topic_id
              topic_url
              username
            ]
          end

          it "returns user's pending posts" do
            request
            expect(pending_posts.pluck("id")).to contain_exactly(*owner_pending_posts.map(&:id))
            expect(pending_posts).to all include(*expected_keys)
          end

          it "returns the user's own pending posts from categories they cannot access" do
            private_category = Fabricate(:private_category, group: Fabricate(:group))
            private_topic = Fabricate(:topic, category: private_category)
            restricted_pending_post =
              Fabricate(
                :reviewable_queued_post,
                target_created_by: user,
                topic: private_topic,
                category: private_category,
                payload: {
                  raw: "own restricted pending post content",
                },
              )

            request

            expect(response).to have_http_status(:ok)
            expect(pending_posts.pluck("id")).to include(restricted_pending_post.id)
            expect(response.body).to include(restricted_pending_post.payload["raw"])
          end
        end

        context "when there aren't any pending posts" do
          it "returns an empty array" do
            request
            expect(pending_posts).to be_empty
          end
        end
      end

      context "when current user is a staff member" do
        let(:current_user) { moderator }

        context "when there are existing pending posts" do
          let!(:owner_pending_posts) do
            Fabricate.times(2, :reviewable_queued_post, target_created_by: user)
          end
          let!(:other_pending_post) { Fabricate(:reviewable_queued_post) }
          let(:expected_keys) do
            %w[
              avatar_template
              category_id
              created_at
              created_by_id
              name
              raw_text
              title
              topic_id
              topic_url
              username
            ]
          end

          it "returns user's pending posts" do
            request
            expect(pending_posts.pluck("id")).to contain_exactly(*owner_pending_posts.map(&:id))
            expect(pending_posts).to all include(*expected_keys)
          end

          it "omits the author's name when `enable_names` is false" do
            SiteSetting.enable_names = false

            request

            expect(pending_posts.pluck("id")).to contain_exactly(*owner_pending_posts.map(&:id))
            expect(pending_posts).to all include(*(expected_keys - %w[name]))
            expect(pending_posts.pluck("username")).to all eq(user.username)
            expect(pending_posts.pluck("name")).to all be_nil
          end
        end

        context "when the user has pending posts in categories the staff member cannot access" do
          it "excludes them from the response" do
            visible_pending_post =
              Fabricate(
                :reviewable_queued_post,
                target_created_by: user,
                payload: {
                  raw: "visible",
                },
              )
            private_category = Fabricate(:private_category, group: Fabricate(:group))
            private_topic = Fabricate(:topic, category: private_category)
            restricted_pending_post =
              Fabricate(
                :reviewable_queued_post,
                target_created_by: user,
                topic: private_topic,
                category: private_category,
                payload: {
                  raw: "restricted pending post content",
                },
              )

            request

            expect(response).to have_http_status(:ok)
            expect(pending_posts.pluck("id")).to contain_exactly(visible_pending_post.id)
            expect(response.body).not_to include(restricted_pending_post.payload["raw"])
          end
        end

        context "when the user's pending posts have different scores" do
          it "orders them by created_at descending" do
            newer_pending_post =
              Fabricate(:reviewable_queued_post, target_created_by: user, created_at: 1.hour.ago)
            older_pending_post =
              Fabricate(:reviewable_queued_post, target_created_by: user, created_at: 2.hours.ago)
            older_pending_post.update_columns(score: 10)

            request

            ids = pending_posts.pluck("id")
            expect(ids).to contain_exactly(newer_pending_post.id, older_pending_post.id)
            expect(ids.index(newer_pending_post.id)).to be < ids.index(older_pending_post.id)
          end
        end

        context "when a pending post is in a category with several moderation groups" do
          it "returns it once" do
            SiteSetting.enable_category_group_moderation = true
            category = Fabricate(:category)
            category.moderating_groups = [Fabricate(:group), Fabricate(:group)]
            pending_post =
              Fabricate(
                :reviewable_queued_post,
                target_created_by: user,
                topic: Fabricate(:topic, category: category),
                category: category,
              )

            request

            expect(pending_posts.pluck("id")).to contain_exactly(pending_post.id)
          end
        end

        context "when there aren't any pending posts" do
          it "returns an empty array" do
            request
            expect(pending_posts).to be_empty
          end
        end
      end

      context "when current user is another user" do
        let(:current_user) { Fabricate(:user) }

        it "does not allow access" do
          request
          expect(response).to have_http_status :not_found
        end
      end
    end
  end

  describe Plugin::Instance do
    describe "#add_permitted_post_create_param" do
      fab!(:user)
      let(:instance) { Plugin::Instance.new }
      let(:request) do
        Proc.new do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 composer_open_duration_msecs: 204,
                 typing_duration_msecs: 100,
                 reply_to_post_number: 123,
                 string_arg: "123",
                 hash_arg: {
                   key1: "val",
                 },
                 array_arg: %w[1 2 3],
               }
        end
      end

      before do
        sign_in(user)
        SiteSetting.fast_typing_threshold = "disabled"
      end

      it "allows strings to be added" do
        request.call
        expect(@controller.send(:create_params)).not_to include(string_arg: "123")

        instance.add_permitted_post_create_param(:string_arg)
        request.call
        expect(@controller.send(:create_params)).to include(string_arg: "123")
      end

      it "allows hashes to be added" do
        instance.add_permitted_post_create_param(:hash_arg)
        request.call
        expect(@controller.send(:create_params)).not_to include(hash_arg: { key1: "val" })

        instance.add_permitted_post_create_param(:hash_arg, :hash)
        request.call
        expect(@controller.send(:create_params)).to include(hash_arg: { key1: "val" })
      end

      it "allows arrays to be added" do
        instance.add_permitted_post_create_param(:array_arg)
        request.call
        expect(@controller.send(:create_params)).not_to include(array_arg: %w[1 2 3])

        instance.add_permitted_post_create_param(:array_arg, :array)
        request.call
        expect(@controller.send(:create_params)).to include(array_arg: %w[1 2 3])
      end
    end
  end
end
