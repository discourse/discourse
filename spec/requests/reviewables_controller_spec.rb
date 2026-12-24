# frozen_string_literal: true

RSpec.describe ReviewablesController do
  shared_context "with a private-message reviewable" do
    fab!(:pm_author, :user)
    fab!(:pm_recipient, :user)
    fab!(:outsider_moderator, :moderator)
    fab!(:pm_topic) { Fabricate(:private_message_topic, user: pm_author, recipient: pm_recipient) }
    fab!(:pm_post) do
      Fabricate(
        :post,
        topic: pm_topic,
        user: pm_author,
        raw: "the confidential body of a private message xyzsecret481",
      )
    end

    fab!(:unescalated_pm_reviewable) do
      ReviewablePost.needs_review!(
        target: pm_post,
        created_by: Discourse.system_user,
        reviewable_by_moderator: true,
      )
    end
  end

  describe "#index" do
    context "when a reviewable targets a private message" do
      include_context "with a private-message reviewable"

      it "returns no private-message reviewable, body, or unseen count to a moderator outside the conversation" do
        sign_in(outsider_moderator)

        get "/review.json"

        expect(response.status).to eq(200)
        listed_ids = response.parsed_body["reviewables"].map { |reviewable| reviewable["id"] }
        expect(listed_ids).not_to include(unescalated_pm_reviewable.id)
        expect(response.body).not_to include(pm_post.raw)
        expect(response.parsed_body["meta"]["unseen_reviewable_count"]).to eq(0)
      end
    end

    context "when anonymous" do
      it "denies listing" do
        get "/review.json"
        expect(response.code).to eq("403")
      end
    end

    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      it "keeps queued posts visible when one cannot be cooked" do
        raw = "An <em>ordinary</em> post & discussion"
        reviewable = Fabricate(:reviewable_queued_post, payload: { "raw" => raw })
        other_reviewable = Fabricate(:reviewable_queued_post)
        other_cooked = PrettyText.cook(other_reviewable.payload["raw"])
        PrettyText.stubs(:cook).returns(other_cooked)
        PrettyText.stubs(:cook).with(raw).raises(MiniRacer::RuntimeError, "Cooking failed")
        Discourse.expects(:warn_exception).with(
          instance_of(MiniRacer::RuntimeError),
          message: "Failed to cook queued post #{reviewable.id}",
        )

        get "/review.json"

        expect(response).to have_http_status(:ok)
        reviews = response.parsed_body["reviewables"].index_by { |item| item["id"] }
        expect(reviews.keys).to contain_exactly(reviewable.id, other_reviewable.id)
        expect(reviews[reviewable.id]["cooked"]).to eq(
          "<pre>An &lt;em&gt;ordinary&lt;/em&gt; post &amp; discussion</pre>",
        )
        expect(reviews[other_reviewable.id]["cooked"]).to eq("<p>hello world post contents.</p>")
      end

      it "includes DSA classification for flagged posts without loading each statement separately" do
        enable_dsa_reporting(
          community_rules: [
            { ground: "Terms, section 3", explanation: "Personal attacks are prohibited." },
          ],
        )
        first_reviewable = Fabricate(:reviewable_flagged_post)
        second_reviewable = Fabricate(:reviewable_flagged_post)
        first_statement = Fabricate(:dsa_statement_of_record, reviewable_id: first_reviewable.id)
        second_statement = Fabricate(:dsa_statement_of_record, reviewable_id: second_reviewable.id)

        queries = track_sql_queries { get "/review.json" }

        expect(response).to have_http_status(:ok)
        reviewables = response.parsed_body["reviewables"].index_by { |reviewable| reviewable["id"] }
        expect(reviewables[first_reviewable.id]["dsa_classification"]).to eq(
          "statement_ids" => [first_statement.id],
        )
        expect(reviewables[second_reviewable.id]["dsa_classification"]).to eq(
          "statement_ids" => [second_statement.id],
        )

        options = response.parsed_body["extras"]["dsa_classification"]
        expect(options["community_rules"]).to eq(
          [
            {
              "id" => DsaStatementOfRecord.community_rules.first["id"],
              "ground" => "Terms, section 3",
              "explanation" => "Personal attacks are prohibited.",
            },
          ],
        )
        expect(options["categories"]).to include(
          "id" => "STATEMENT_CATEGORY_ILLEGAL_OR_HARMFUL_SPEECH",
          "name" => "Illegal or harmful speech",
        )
        expect(options["default_category"]).to eq("STATEMENT_CATEGORY_OTHER_VIOLATION_TC")
        expect(queries.count { |sql| sql.include?('FROM "dsa_statement_of_records"') }).to eq(1)
      end

      it "returns empty JSON when nothing to review" do
        get "/review.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to eq([])
      end

      it "loads the acting user behind every author penalty in one query" do
        silencers =
          3.times.map do
            author = Fabricate(:user, refresh_auto_groups: true)
            flagged_post = Fabricate(:post, user: author)
            silencer = Fabricate(:moderator)
            UserSilencer.silence(author, silencer, post_id: flagged_post.id)
            PostActionCreator.spam(Fabricate(:user, refresh_auto_groups: true), flagged_post)
            silencer
          end

        queries = track_sql_queries { get "/review.json" }

        loaded_one_by_one =
          silencers.select do |silencer|
            queries.any? { |sql| sql.include?(%Q("users"."id" = #{silencer.id} LIMIT 1)) }
          end

        expect(loaded_one_by_one).to eq([])
      end

      it "returns JSON with reviewable content" do
        reviewable = Fabricate(:reviewable_flagged_post)

        get "/review.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present

        json_review = json["reviewables"][0]
        expect(json_review["id"]).to eq(reviewable.id)
        expect(json_review["created_by_id"]).to eq(reviewable.created_by_id)
        expect(json_review["status"]).to eq(Reviewable.statuses[:pending])
        expect(json_review["type"]).to eq("ReviewableFlaggedPost")
        expect(json_review["target_created_by_id"]).to eq(reviewable.target_created_by_id)
        expect(json_review["score"]).to eq(reviewable.score)
        expect(json_review["version"]).to eq(reviewable.version)

        expect(json["users"].any? { |u| u["id"] == reviewable.created_by_id }).to eq(true)
        expect(json["users"].any? { |u| u["id"] == reviewable.target_created_by_id }).to eq(true)

        expect(json["meta"]["reviewable_count"]).to eq(1)
        expect(json["meta"]["unseen_reviewable_count"]).to eq(1)
        expect(json["meta"]["status"]).to eq("pending")
      end

      it "scopes action ids to their reviewable so confirmations name the right user" do
        flagger = Fabricate(:user, trust_level: TrustLevel[3])
        first = PostActionCreator.spam(flagger, Fabricate(:post)).reviewable
        second = PostActionCreator.spam(flagger, Fabricate(:post)).reviewable

        get "/review.json"
        expect(response.code).to eq("200")
        json = response.parsed_body

        action_ids = json["actions"].map { |a| a["id"] }
        expect(action_ids).to eq(action_ids.uniq)
        expect(json["bundled_actions"].map { |b| b["id"] }).to eq(
          json["bundled_actions"].map { |b| b["id"] }.uniq,
        )

        [first, second].each do |reviewable|
          action = json["actions"].find { |a| a["id"] == "#{reviewable.id}-post-delete_user_block" }

          expect(action["action_name"]).to eq("post-delete_user_block")
          expect(action["confirm_message"]).to eq(
            I18n.t(
              "reviewables.actions.reject_user.block.confirm",
              username: reviewable.target_created_by.username,
            ),
          )
        end
      end

      context "with trashed topics and posts" do
        fab!(:post1, :post)
        fab!(:reviewable) do
          Fabricate(
            :reviewable,
            target_id: post1.id,
            target_type: "Post",
            topic: post1.topic,
            type: "ReviewableFlaggedPost",
            category: post1.topic.category,
          )
        end
        fab!(:moderator)
        let(:topic) { post1.topic }

        fab!(:category_mod, :user)
        fab!(:group)
        fab!(:group_user) { GroupUser.create!(group_id: group.id, user_id: category_mod.id) }
        fab!(:mod_group) do
          CategoryModerationGroup.create!(category_id: post1.topic.category.id, group_id: group.id)
        end

        it "supports returning information for trashed topics and posts to staff" do
          sign_in(moderator)

          topic.trash!
          post1.trash!

          get "/review.json"
          expect(response.code).to eq("200")
          json = response.parsed_body

          reviewable_json = json["reviewables"].find { |r| r["id"] == reviewable.id }
          topic_json = json["topics"].find { |t| t["id"] == topic.id }

          expect(reviewable_json["raw"]).to eq(post1.raw)
          expect(reviewable_json["deleted_at"]).to be_present
          expect(topic_json["title"]).to eq(topic.title)
        end

        it "returns information for trashed topics and posts to category mods" do
          SiteSetting.enable_category_group_moderation = true
          sign_in(category_mod)
          post1.trash!
          topic.trash!

          get "/review.json"
          expect(response).to have_http_status(:ok)
          json = response.parsed_body

          reviewable_json = json["reviewables"].find { |r| r["id"] == reviewable.id }
          expect(reviewable_json["raw"]).to eq(post1.raw)
          expect(reviewable_json["cooked"]).to eq(post1.cooked)
          expect(reviewable_json["deleted_at"]).to be_present
          expect(reviewable_json).not_to have_key("blank_post")
          expect(json["topics"].find { |item| item["id"] == topic.id }["title"]).to eq(topic.title)
        end

        it "excludes inaccessible whispers from the list and counts" do
          SiteSetting.enable_category_group_moderation = true
          post1.update_column(:post_type, Post.types[:whisper])
          sign_in(category_mod)

          get "/review.json"

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["reviewables"]).to be_empty
          expect(response.parsed_body["meta"]["total_rows_reviewables"]).to eq(0)
          expect(response.parsed_body["meta"]["unseen_reviewable_count"]).to eq(0)
        end
      end

      it "supports filtering by flag reason" do
        # this is not flagged by the user
        reviewable = Fabricate(:reviewable)
        reviewable.reviewable_scores.create!(
          user: admin,
          score: 1000,
          status: "pending",
          reviewable_score_type: 1,
        )

        reviewable = Fabricate(:reviewable)
        user = Fabricate(:user)
        reviewable.reviewable_scores.create!(
          user: user,
          score: 1000,
          status: "pending",
          reviewable_score_type: 2,
        )

        get "/review.json?score_type=1"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"].length).to eq(1)
      end

      it "supports filtering by flagged_by" do
        # this is not flagged by the user
        reviewable = Fabricate(:reviewable)
        reviewable.reviewable_scores.create!(
          user: admin,
          score: 1000,
          status: "pending",
          reviewable_score_type: 1,
        )

        reviewable = Fabricate(:reviewable)
        user = Fabricate(:user)
        reviewable.reviewable_scores.create!(
          user: user,
          score: 1000,
          status: "pending",
          reviewable_score_type: 1,
        )

        get "/review.json?flagged_by=#{user.username}"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"].length).to eq(1)
      end

      it "supports filtering by score" do
        get "/review.json?min_score=1000"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_blank
      end

      it "supports offsets" do
        get "/review.json?offset=100"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_blank
      end

      it "supports filtering by type" do
        Fabricate(:reviewable)
        get "/review.json?type=ReviewableUser"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present
      end

      it "raises an error with an invalid type" do
        get "/review.json?type=ReviewableMadeUp"
        expect(response.code).to eq("400")
      end

      it "supports filtering by status" do
        Fabricate(:reviewable, status: Reviewable.statuses[:approved])

        get "/review.json?type=ReviewableUser&status=pending"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_blank

        Fabricate(:reviewable, status: Reviewable.statuses[:approved])
        get "/review.json?type=ReviewableUser&status=approved"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present

        get "/review.json?type=ReviewableUser&status=reviewed"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present

        get "/review.json?type=ReviewableUser&status=all"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present
      end

      it "raises an error with an invalid status" do
        get "/review.json?status=xyz"
        expect(response.code).to eq("400")
      end

      it "supports filtering by outcome and says which reviewables are approval-style" do
        rejected_post =
          Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:rejected], score: 10)
        agreed_flag =
          Fabricate(:reviewable_flagged_post, status: Reviewable.statuses[:approved], score: 10)

        get "/review.json?status=problem_confirmed"

        expect(response.status).to eq(200)
        expect(
          response.parsed_body["reviewables"].map { |json| [json["id"], json["approval_style"]] },
        ).to contain_exactly([rejected_post.id, true], [agreed_flag.id, false])
      end

      it "supports filtering by category_id" do
        other_category = Fabricate(:category)
        r = Fabricate(:reviewable)
        get "/review.json?category_id=#{other_category.id}"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_blank

        get "/review.json?category_id=#{r.category_id}"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present

        # By default all categories are returned
        get "/review.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present
      end

      it "uses the ReviewableUser serializer for its fields" do
        Jobs.run_immediately!
        SiteSetting.must_approve_users = true
        user = Fabricate(:user)
        user.activate
        reviewable = ReviewableUser.find_by(target: user)

        get "/review.json"
        expect(response.code).to eq("200")
        json = response.parsed_body

        json_review = json["reviewables"][0]
        expect(json_review["id"]).to eq(reviewable.id)
        expect(json_review["user_id"]).to eq(user.id)
      end

      it "hides full names from moderators when names are disabled" do
        Jobs.run_immediately!
        SiteSetting.must_approve_users = true
        SiteSetting.enable_names = false
        user = Fabricate(:user, name: "Private Review Name")
        user.activate
        reviewable = ReviewableUser.find_by(target: user)
        moderator = Fabricate(:moderator)
        sign_in(moderator)

        get "/review.json?type=ReviewableUser"

        expect(response).to have_http_status(:ok)
        json_review =
          response.parsed_body["reviewables"].find { |item| item["id"] == reviewable.id }
        expect(json_review.dig("payload", "name")).to be_nil

        sign_in(admin)
        get "/review.json?type=ReviewableUser"

        expect(response).to have_http_status(:ok)
        admin_review =
          response.parsed_body["reviewables"].find { |item| item["id"] == reviewable.id }
        expect(admin_review.dig("payload", "name")).to eq(user.name)
      end

      it "returns correct error message if ReviewableUser not found" do
        sign_in(admin)
        Jobs.run_immediately!
        SiteSetting.must_approve_users = true
        user = Fabricate(:user)
        user.activate
        reviewable = ReviewableUser.find_by(target: user)

        put "/review/#{reviewable.id}/perform/delete_user.json?version=0"
        expect(response.code).to eq("200")

        put "/review/#{reviewable.id}/perform/delete_user.json?version=0&index=2"
        expect(response.code).to eq("404")
        json = response.parsed_body

        expect(json["error_type"]).to eq("not_found")
        expect(json["errors"][0]).to eq(I18n.t("reviewables.already_handled_and_user_not_exist"))
      end

      it "returns a readable error message if reject_reason is too long, does not send email, and does not delete the user" do
        sign_in(admin)
        Jobs.run_immediately!
        SiteSetting.must_approve_users = true
        user = Fabricate(:user)
        user.activate
        reviewable = ReviewableUser.find_by(target: user)

        expect {
          put "/review/#{reviewable.id}/perform/delete_user.json?version=0",
              params: {
                send_email: true,
                reject_reason: "a" * 3000,
              }
        }.to not_change { ActionMailer::Base.deliveries.size }.and not_change { User.count }

        expect(response.code).to eq("422")
        expect(response.parsed_body["errors"]).to eq(
          ["Reject reason " + I18n.t("errors.messages.too_long", count: 2000)],
        )
      end

      context "when filtering by range" do
        let(:from) { 3.days.ago.strftime("%F") }
        let(:to) { 1.day.ago.strftime("%F") }

        let(:reviewables) { response.parsed_body["reviewables"] }

        it "returns an empty array when no reviewable matches the date range" do
          Fabricate(:reviewable)

          get "/review.json?from_date=#{from}&to_date=#{to}"

          expect(reviewables).to eq([])
        end

        it "returns reviewable content that matches the date range" do
          reviewable = Fabricate(:reviewable, created_at: 2.days.ago)

          get "/review.json?from_date=#{from}&to_date=#{to}"

          json_review = reviewables.first
          expect(json_review["id"]).to eq(reviewable.id)
        end
      end

      context "with user custom field" do
        before do
          plugin = Plugin::Instance.new
          plugin.allow_public_user_custom_field :public_field
        end

        after { DiscoursePluginRegistry.reset! }

        it "returns user data with custom fields" do
          user = Fabricate(:user)
          user.custom_fields["public_field"] = "public"
          user.custom_fields["private_field"] = "private"
          user.save!

          reviewable = Fabricate(:reviewable_flagged_post, target_created_by: user)

          get "/review.json"
          json = response.parsed_body
          expect(json["users"]).to be_present
          expect(
            json["users"].any? do |u|
              u["id"] == reviewable.target_created_by_id &&
                u["custom_fields"]["public_field"] == "public"
            end,
          ).to eq(true)
          expect(
            json["users"].any? do |u|
              u["id"] == reviewable.target_created_by_id &&
                u["custom_fields"]["private_field"] == "private"
            end,
          ).to eq(false)
        end
      end

      it "supports filtering by id" do
        reviewable_a = Fabricate(:reviewable)
        _reviewable_b = Fabricate(:reviewable)

        get "/review.json?ids[]=#{reviewable_a.id}"

        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewables"]).to be_present
        expect(json["reviewables"].size).to eq(1)
      end

      it "doesn't cause N+1 queries when flagged posts have localizations" do
        SiteSetting.content_localization_enabled = true
        admin.update!(locale: "ja")
        reviewables =
          2.times.map do
            post = Fabricate(:post, raw: "Original post", locale: "en")
            Fabricate(
              :post_localization,
              post: post,
              cooked: "<p>Translated post</p>",
              locale: "ja",
            )

            Fabricate(
              :reviewable_flagged_post,
              target: post,
              target_created_by: post.user,
              topic: post.topic,
            )
          end

        I18n.with_locale(:ja) do
          queries =
            track_sql_queries do
              get "/review.json"
              expect(response.status).to eq(200)
            end

          post_localization_queries =
            queries.select { |query| query.match?(/FROM "?post_localizations"?/) }

          expect(post_localization_queries.size).to eq(1)
          expect(
            response.parsed_body["reviewables"].map { |reviewable| reviewable["id"] },
          ).to include(*reviewables.map(&:id))
          expect(
            response.parsed_body["reviewables"]
              .select { |reviewable| reviewables.map(&:id).include?(reviewable["id"]) }
              .map { |reviewable| reviewable["cooked"] },
          ).to all(eq("<p>Translated post</p>"))
        end
      end

      context "with reviewable notes" do
        fab!(:moderator)
        fab!(:reviewable)

        it "doesn't cause N+1 queries when notes are added" do
          # post sign-in warmup
          get "/review.json"

          post "/reviewables/#{reviewable.id}/notes.json",
               params: {
                 reviewable_note: {
                   content: "This is a test note",
                 },
               }

          initial_sql_queries =
            track_sql_queries do
              get "/review.json"
              expect(response.status).to eq(200)
            end

          sign_in(moderator)

          post "/reviewables/#{reviewable.id}/notes.json",
               params: {
                 reviewable_note: {
                   content: "This is another test note",
                 },
               }

          sign_in(admin)

          # second post sign-in warmup
          get "/review.json"

          new_sql_queries =
            track_sql_queries do
              get "/review.json"
              expect(response.status).to eq(200)
            end

          expect(new_sql_queries.count).to eq(initial_sql_queries.count)
        end
      end
    end
  end

  describe "#perform" do
    context "when DSA classification is provided" do
      fab!(:admin)
      fab!(:flagged_post, :post)

      fab!(:reviewable) do
        Fabricate(
          :reviewable_flagged_post,
          target: flagged_post,
          target_created_by: flagged_post.user,
          topic: flagged_post.topic,
          category: flagged_post.topic.category,
        )
      end

      let(:rule) { { ground: "Be respectful", explanation: "Personal attacks are not allowed." } }

      let(:classification) do
        {
          community_rule: DsaStatementOfRecord.community_rules.first.fetch("id"),
          category: "STATEMENT_CATEGORY_OTHER_VIOLATION_TC",
        }
      end

      before do
        enable_dsa_reporting(community_rules: [rule])
        sign_in(admin)
      end

      it "classifies the new statement using the configured rule and records a note" do
        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
              dsa_classification: classification,
            }

        expect(response).to have_http_status(:ok)
        expect(flagged_post.reload).to be_trashed
        statement = reviewable.dsa_statement_of_records.sole
        expect(statement).to be_ready
        expect(statement.payload).to include(
          "incompatible_content_ground" => rule[:ground],
          "incompatible_content_explanation" => rule[:explanation],
          "category" => classification[:category],
        )
        expect(reviewable.reviewable_notes.sole.content).to include(rule[:ground])
      end

      it "rejects an unknown rule before moderation" do
        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
              dsa_classification: classification.merge(community_rule: "unknown-rule"),
            }

        expect(response).to have_http_status(:bad_request)
        expect(reviewable.reload).to be_pending
        expect(flagged_post.reload).not_to be_trashed
        expect(reviewable.dsa_statement_of_records).to be_empty
      end

      it "rejects a string before moderation" do
        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
              dsa_classification: "invalid",
            }

        expect(response).to have_http_status(:bad_request)
        expect(reviewable.reload).to be_pending
        expect(flagged_post.reload).not_to be_trashed
        expect(reviewable.dsa_statement_of_records).to be_empty
      end

      it "rejects an invalid category before moderation" do
        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
              dsa_classification: classification.merge(category: "unknown-category"),
            }

        expect(response).to have_http_status(:bad_request)
        expect(reviewable.reload).to be_pending
        expect(flagged_post.reload).not_to be_trashed
        expect(reviewable.dsa_statement_of_records).to be_empty
      end

      it "preserves optional classification for existing clients" do
        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
            }

        expect(response).to have_http_status(:ok)
        expect(flagged_post.reload).to be_trashed
        expect(reviewable.dsa_statement_of_records.sole).to be_pending
      end

      it "rejects classification when reporting has been disabled" do
        SiteSetting.dsa_reporting_enabled = false

        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
              dsa_classification: classification,
            }

        expect(response).to have_http_status(:forbidden)
        expect(reviewable.reload).to be_pending
        expect(flagged_post.reload).not_to be_trashed
      end

      it "lets a category moderator classify an action in their category" do
        category_moderator = Fabricate(:user)
        group = Fabricate(:group)
        group.add(category_moderator)
        Fabricate(:category_moderation_group, group: group, category: flagged_post.topic.category)
        SiteSetting.enable_category_group_moderation = true
        sign_in(category_moderator)

        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
              dsa_classification: classification,
            }

        expect(response).to have_http_status(:ok)
        expect(flagged_post.reload).to be_trashed
        expect(reviewable.dsa_statement_of_records.sole).to be_ready
      end

      it "rejects classification with an action outside the moderator's category" do
        category_moderator = Fabricate(:user)
        group = Fabricate(:group)
        group.add(category_moderator)
        moderated_post = Fabricate(:post, topic: Fabricate(:topic, category: Fabricate(:category)))
        moderated_reviewable =
          Fabricate(
            :reviewable_flagged_post,
            target: moderated_post,
            target_created_by: moderated_post.user,
            topic: moderated_post.topic,
            category: moderated_post.topic.category,
          )
        Fabricate(:category_moderation_group, group: group, category: moderated_post.topic.category)
        SiteSetting.enable_category_group_moderation = true
        sign_in(category_moderator)

        get "/review/#{moderated_reviewable.id}.json"

        expect(response).to have_http_status(:ok)

        put "/review/#{reviewable.id}/perform/delete_and_agree.json",
            params: {
              version: reviewable.version,
              dsa_classification: classification,
            }

        expect(response).to have_http_status(:not_found)
        expect(reviewable.reload).to be_pending
        expect(flagged_post.reload).not_to be_trashed
        expect(reviewable.dsa_statement_of_records).to be_empty
      end
    end

    context "when a reviewable targets a private message" do
      include_context "with a private-message reviewable"

      it "returns 404 and leaves the post intact for a moderator outside the conversation" do
        sign_in(outsider_moderator)

        put "/review/#{unescalated_pm_reviewable.id}/perform/reject_and_delete.json",
            params: {
              version: unescalated_pm_reviewable.version,
            }

        expect(response.status).to eq(404)
        expect(pm_post.reload.trashed?).to eq(false)
      end
    end

    context "when anonymous" do
      it "denies performing" do
        put "/review/123/perform/approve.json"
        expect(response.code).to eq("403")
      end
    end

    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      context "when performing as a moderator" do
        fab!(:reviewable)
        before { sign_in(Fabricate(:moderator)) }

        context "when performing agree_and_edit on a flagged post reviewable" do
          it "rejects agree_and_edit on a flagged post reviewable without saved revision evidence" do
            flagged = Fabricate(:reviewable_flagged_post)

            put "/review/#{flagged.id}/perform/agree_and_edit.json",
                params: {
                  version: flagged.version,
                }

            expect(response).to have_http_status(:bad_request)
            expect(flagged.reload).to be_pending
          end

          it "approves a flagged post reviewable through agree_and_edit with the saved post version" do
            sign_in(admin)
            flagged_post = Fabricate(:post, version: 2, public_version: 2)
            flagged = Fabricate(:reviewable_flagged_post, target: flagged_post)
            Fabricate(:post_revision, post: flagged_post, number: flagged_post.version)

            put "/review/#{flagged.id}/perform/agree_and_edit.json",
                params: {
                  version: flagged.version,
                  post_version: flagged_post.version,
                }

            expect(response).to have_http_status(:ok)
            expect(response.parsed_body.dig("reviewable_perform_result", "success")).to eq(true)
            expect(flagged.reload).to be_approved
          end
        end

        it "suspends a flagged post's author and deletes the post when the moderator selects both actions" do
          flagged_post = Fabricate(:post)
          flagged =
            Fabricate(
              :reviewable_flagged_post,
              target: flagged_post,
              target_created_by: flagged_post.user,
            )
          expiry = 2.days.from_now.change(usec: 0)

          put "/review/#{flagged.id}/perform/agree_and_suspend.json",
              params: {
                version: flagged.version,
                reason: "Repeated spam",
                suspend_until: expiry.iso8601,
                post_action: "delete",
              }

          expect(response).to have_http_status(:ok)
          expect(flagged.reload).to be_approved
          expect(flagged_post.user.reload.suspended_till).to eq(expiry)
          expect(flagged_post.user.suspend_record.details).to eq("Repeated spam")
          expect(flagged_post.reload).to be_trashed
          expect(response.parsed_body.dig("reviewable_perform_result", "success")).to eq(true)
        end

        it "suspends a flagged post's author and deletes the post with a preset reason" do
          flagged_post = Fabricate(:post)
          flagged =
            Fabricate(
              :reviewable_flagged_post,
              target: flagged_post,
              target_created_by: flagged_post.user,
            )
          expiry = 2.days.from_now.change(usec: 0)

          put "/review/#{flagged.id}/perform/agree_and_suspend.json",
              params: {
                version: flagged.version,
                reason_key: "combative",
                suspend_until: expiry.iso8601,
                post_action: "delete",
              }

          expect(response).to have_http_status(:ok)
          expect(flagged.reload).to be_approved
          expect(flagged_post.user.reload.suspended_till).to eq(expiry)
          expect(flagged_post.user.suspend_record.details).to eq(
            I18n.t("admin_js.admin.user.suspend_reasons.combative"),
          )
          expect(flagged_post.reload).to be_trashed
          expect(response.parsed_body.dig("reviewable_perform_result", "success")).to eq(true)
        end

        it "silences the author and rejects a queued post" do
          queued = Fabricate(:reviewable_queued_post)
          expiry = 2.days.from_now.change(usec: 0)

          put "/review/#{queued.id}/perform/reject_and_silence.json",
              params: {
                version: queued.version,
                reason: "Repeated spam",
                silenced_till: expiry.iso8601,
              }

          expect(response).to have_http_status(:ok)
          expect(queued.reload).to be_rejected
          expect(queued.target_created_by.reload.silenced_till).to eq(expiry)
        end

        it "rejects missing penalty details without resolving the reviewable" do
          flagged = Fabricate(:reviewable_flagged_post)

          put "/review/#{flagged.id}/perform/agree_and_silence.json",
              params: {
                version: flagged.version,
              }

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body["errors"]).to be_present
          expect(flagged.reload).to be_pending
          expect(flagged.target_created_by.reload).not_to be_silenced
        end

        it "does not lift an unrelated silence when a category moderator approves a queued post" do
          SiteSetting.enable_category_group_moderation = true
          group_user = Fabricate(:group_user)
          category = Fabricate(:category)
          Fabricate(:category_moderation_group, category:, group: group_user.group)
          queued =
            Fabricate(:reviewable_queued_post, topic: Fabricate(:topic, category:), category:)
          UserSilencer.silence(queued.target_created_by, Fabricate(:admin), reason: "unrelated")
          sign_in(group_user.user)

          put "/review/#{queued.id}/perform/approve_post.json", params: { version: queued.version }

          expect(response.status).to eq(200)
          expect(queued.reload).to be_approved
          expect(queued.target_created_by.reload).to be_silenced
        end

        it "returns 404 to category moderators for an inaccessible whisper" do
          SiteSetting.enable_category_group_moderation = true
          group_user = Fabricate(:group_user)
          whisper = Fabricate(:whisper)
          Fabricate(
            :category_moderation_group,
            category: whisper.topic.category,
            group: group_user.group,
          )
          flagged_whisper =
            Fabricate(
              :reviewable,
              target_id: whisper.id,
              target_type: "Post",
              topic: whisper.topic,
              type: "ReviewableFlaggedPost",
              category: whisper.topic.category,
            )
          sign_in(group_user.user)

          put "/review/#{flagged_whisper.id}/perform/ignore.json",
              params: {
                version: flagged_whisper.version,
              }

          expect(response).to have_http_status(:not_found)
          expect(flagged_whisper.reload).to be_pending
        end

        it "includes the statuses of the other reviewables resolved by the action in the response" do
          sign_in(Fabricate(:admin))
          spammer = Fabricate(:user, refresh_auto_groups: true)
          flagger = Fabricate(:user, refresh_auto_groups: true)
          acted_flag = PostActionCreator.spam(flagger, Fabricate(:post, user: spammer)).reviewable
          queued_post =
            Fabricate(
              :reviewable_queued_post,
              created_by: Discourse.system_user,
              target_created_by: spammer,
            )

          put "/review/#{acted_flag.id}/perform/delete_user_block.json?version=#{acted_flag.version}"

          expect(response.status).to eq(200)
          expect(response.parsed_body.dig("reviewable_perform_result", "reviewable_updates")).to eq(
            queued_post.id.to_s => {
              "status" => Reviewable.statuses[:rejected],
            },
          )
        end

        it "returns 404 when the reviewable does not exist" do
          put "/review/12345/perform/approve_user.json?version=0"
          expect(response.code).to eq("404")
        end

        it "validates the presence of an action" do
          put "/review/#{reviewable.id}/perform/nope.json?version=#{reviewable.version}"
          expect(response.code).to eq("403")
        end

        it "ensures the user can see the reviewable" do
          reviewable.update_column(:reviewable_by_moderator, false)
          put "/review/#{reviewable.id}/perform/approve_user.json?version=#{reviewable.version}"
          expect(response.code).to eq("404")
        end

        it "can properly return errors" do
          qp = Fabricate(:reviewable_queued_post_topic, topic_id: -100)
          version = qp.version
          put "/review/#{qp.id}/perform/approve_post.json?version=#{version}"
          expect(response.code).to eq("422")
          result = response.parsed_body
          expect(result["errors"]).to be_present
          expect(qp.reload.version).to eq(version)
        end

        it "returns a validation error when approving a queued topic with scalar tags" do
          SiteSetting.tagging_enabled = true
          queued_post = Fabricate(:reviewable_queued_post_topic)
          queued_post.update!(payload: queued_post.payload.merge("tags" => "macos"))

          expect do
            put "/review/#{queued_post.id}/perform/approve_post.json",
                params: {
                  version: queued_post.version,
                }
          end.not_to change(Post, :count)

          expect(response.status).to eq(400)
          expect(response.parsed_body["errors"]).to include(
            I18n.t("invalid_params", message: "tags"),
          )
          expect(queued_post.reload).to be_pending
          expect(queued_post.version).to eq(0)
        end

        it "requires a version parameter" do
          put "/review/#{reviewable.id}/perform/approve_user.json"
          expect(response.code).to eq("422")
          result = response.parsed_body
          expect(result["errors"]).to be_present
        end

        it "succeeds for a valid action" do
          other_reviewable = Fabricate(:reviewable)

          SiteSetting.must_approve_users = true
          put "/review/#{reviewable.id}/perform/approve_user.json?version=#{reviewable.version}"
          expect(response.code).to eq("200")
          json = response.parsed_body
          expect(json["reviewable_perform_result"]["success"]).to eq(true)
          expect(json["reviewable_perform_result"]["version"]).to eq(1)
          expect(json["reviewable_perform_result"]["remove_reviewable_ids"]).to eq([reviewable.id])
          expect(json["reviewable_perform_result"]["reviewable_count"]).to eq(1)

          expect(reviewable.reload.version).to eq(1)
          expect(other_reviewable.reload.version).to eq(0)

          job = Jobs::CriticalUserEmail.jobs.first
          expect(job).to be_present
          expect(job["args"][0]["type"]).to eq("signup_after_approval")
        end

        it "doesn't send email when `send_email` is false" do
          _other_reviewable = Fabricate(:reviewable)

          SiteSetting.must_approve_users = true
          put "/review/#{reviewable.id}/perform/approve_user.json?version=#{reviewable.version}&send_email=false"

          job = Jobs::CriticalUserEmail.jobs.first
          expect(job).to be_blank
        end

        it "keeps removed likes removed after deleting and recovering a flagged post" do
          admin = Fabricate(:admin)
          flagger = Fabricate(:user, refresh_auto_groups: true)
          post = Fabricate(:post)
          like = PostActionCreator.like(flagger, post).post_action
          PostActionDestroyer.destroy(flagger, post, :like)
          flagged_reviewable = PostActionCreator.spam(flagger, post).reviewable
          sign_in(admin)

          put "/review/#{flagged_reviewable.id}/perform/delete_and_agree.json",
              params: {
                version: flagged_reviewable.version,
              }

          expect(response).to have_http_status(:ok)
          PostDestroyer.new(admin, post.reload).recover

          expect(like.reload).to be_trashed
        end

        it "releases a deleted topic's claim when agreeing and silencing" do
          SiteSetting.reviewable_claiming = "optional"
          admin = Fabricate(:admin)
          flagger = Fabricate(:user, refresh_auto_groups: true)
          post = Fabricate(:post)
          flagged_reviewable = PostActionCreator.spam(flagger, post).reviewable
          claim = Fabricate(:reviewable_claimed_topic, topic: post.topic, user: admin)
          PostDestroyer.new(admin, post, reviewable_id: flagged_reviewable.id).destroy
          sign_in(admin)

          put "/review/#{flagged_reviewable.id}/perform/agree_and_silence.json",
              params: {
                version: flagged_reviewable.reload.version,
                reason: "Repeated spam",
                silenced_till: 1.day.from_now,
              }

          expect(response).to have_http_status(:ok)
          expect(flagged_reviewable.reload).to be_approved
          expect(ReviewableClaimedTopic.exists?(claim.id)).to eq(false)
          expect(post.reload).to be_trashed
        end

        context "with claims" do
          fab!(:qp, :reviewable_queued_post)

          it "fails when reviewables must be claimed" do
            SiteSetting.reviewable_claiming = "required"
            put "/review/#{qp.id}/perform/approve_post.json?version=#{qp.version}"
            expect(response.code).to eq("422")
          end

          it "fails when optional claims are claimed by others" do
            SiteSetting.reviewable_claiming = "optional"
            ReviewableClaimedTopic.create!(topic_id: qp.topic_id, user: Fabricate(:admin))
            put "/review/#{qp.id}/perform/approve_post.json?version=#{qp.version}"
            expect(response.code).to eq("422")
            expect(response.parsed_body["errors"]).to match_array(
              ["This item has been claimed by another user."],
            )
          end

          it "works when claims are optional" do
            SiteSetting.reviewable_claiming = "optional"
            put "/review/#{qp.id}/perform/approve_post.json?version=#{qp.version}"
            expect(response.code).to eq("200")
          end
        end

        describe "simultaneous perform" do
          it "fails when the version is wrong" do
            put "/review/#{reviewable.id}/perform/approve_user.json?version=#{reviewable.version + 1}"
            expect(response.code).to eq("409")
            json = response.parsed_body
            expect(json["errors"]).to be_present
          end
        end

        describe "ReviewableFlaggedPost with deleted post" do
          fab!(:admin)
          fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
          fab!(:post)

          before do
            sign_in(admin)
            SiteSetting.reviewable_claiming = "optional"
          end

          it "allows performing actions on reviewable when post is deleted" do
            result = PostActionCreator.spam(user, post)
            reviewable = result.reviewable

            expect(reviewable.pending?).to eq(true)
            expect(reviewable.target_id).to eq(post.id)

            # Delete the post but keep reviewable pending
            PostDestroyer.new(admin, post, reviewable_id: reviewable.id).destroy
            reviewable.reload
            post.reload

            expect(post.deleted_at).not_to be_nil
            expect(reviewable.pending?).to eq(true),
            "Reviewable should still be pending after post deletion"

            put "/review/#{reviewable.id}/perform/agree_and_keep_deleted.json?version=#{reviewable.version}"

            expect(response.status).to eq(200),
            "Expected 200 but got #{response.status}. " \
              "This means target association is not loading as expected. " \
              "Body: #{response.parsed_body}"

            json = response.parsed_body
            expect(json.dig("reviewable_perform_result", "success")).to eq(true)

            reviewable.reload
            expect(reviewable.approved?).to eq(true)
          end

          it "does not return 403 when reviewable has deleted post" do
            result = PostActionCreator.spam(user, post)
            reviewable = result.reviewable

            # Delete the post but keep reviewable pending
            PostDestroyer.new(admin, post, reviewable_id: reviewable.id).destroy
            reviewable.reload

            expect(reviewable.pending?).to eq(true), "Reviewable should still be pending"

            put "/review/#{reviewable.id}/perform/agree_and_keep_deleted.json?version=#{reviewable.version}"

            expect(response.status).not_to eq(403),
            "Got 403 InvalidAction. " \
              "This means actions_for returned empty due to post.blank? being true. " \
              "The preload: false fix should prevent this."

            expect(response.status).to eq(200)
          end
        end

        context "with revise_and_reject_post" do
          subject(:feedback_message) do
            author.topics_allowed.find_by!(subtype: TopicSubtype.system_message).first_post
          end

          fab!(:author, :user)
          fab!(:restricted_category) { Fabricate(:private_category, group: Fabricate(:group)) }
          fab!(:queued_post) do
            Fabricate(
              :reviewable_queued_post,
              target_created_by: author,
              payload: {
                raw: "Text ##{restricted_category.slug}",
              },
            )
          end

          before do
            put "/review/#{queued_post.id}/perform/revise_and_reject_post.json",
                params: {
                  version: queued_post.version,
                  revise_reason: "Other",
                  revise_feedback: "Text",
                }
          end

          it "cooks the feedback message for its recipient" do
            expect(feedback_message.cooked).not_to include(restricted_category.name)
          end
        end
      end

      describe "with reviewable params added via plugin API" do
        class ::ReviewablePhony < Reviewable
          def build_actions(actions, guardian, _args)
            return [] unless pending?

            actions.add(:approve_phony) { |action| action.label = "js.phony.review.approve" }
          end

          def perform_approve_phony(performed_by, args)
            MessageBus.publish("/phony-reviewable-test", { args: args }, user_ids: [1])
            create_result(:success, :approved)
          end
        end

        before do
          plugin = Plugin::Instance.new
          plugin.add_permitted_reviewable_param(:reviewable_phony, :fake_id)
        end

        after { DiscoursePluginRegistry.reset! }

        fab!(:reviewable_phony) { Fabricate(:reviewable, type: "ReviewablePhony") }

        it "passes the added param into the reviewable class' perform method" do
          MessageBus.expects(:publish).with(
            "/phony-reviewable-test",
            { args: { :version => reviewable_phony.version, "fake_id" => "2" } },
            user_ids: [1],
          )

          MessageBus.expects(:publish).with(
            "/reviewable_action",
            {
              success: true,
              remove_reviewable_ids: [reviewable_phony.id],
              reviewable_id: reviewable_phony.id,
              version: 1,
              reviewable_count: 0,
              unseen_reviewable_count: 0,
            },
            group_ids: [3],
          )

          put "/review/#{reviewable_phony.id}/perform/approve_phony.json?version=#{reviewable_phony.version}",
              params: {
                fake_id: 2,
              }
          expect(response.status).to eq(200)
        end
      end
    end
  end

  describe "#settings" do
    context "when anonymous" do
      it "denies settings" do
        get "/review/settings.json"
        expect(response.code).to eq("403")
      end
    end

    context "when regular user" do
      before { sign_in(Fabricate(:user)) }

      it "does not allow settings" do
        get "/review/settings.json"
        expect(response.code).to eq("403")
      end
    end

    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      it "renders the settings as JSON" do
        get "/review/settings.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewable_settings"]).to be_present
        expect(json["reviewable_score_types"]).to be_present
      end

      it "allows the settings to be updated" do
        put "/review/settings.json",
            params: {
              reviewable_priorities: {
                8 => Reviewable.priorities[:medium],
              },
            }
        expect(response.code).to eq("200")
        pa = PostActionType.find_by(id: 8)
        expect(pa.reviewable_priority).to eq(Reviewable.priorities[:medium])
        expect(pa.score_bonus).to eq(5.0)

        put "/review/settings.json",
            params: {
              reviewable_priorities: {
                8 => Reviewable.priorities[:low],
              },
            }
        expect(response.code).to eq("200")
        pa = PostActionType.find_by(id: 8)
        expect(pa.reviewable_priority).to eq(Reviewable.priorities[:low])
        expect(pa.score_bonus).to eq(0.0)

        put "/review/settings.json",
            params: {
              reviewable_priorities: {
                8 => Reviewable.priorities[:high],
              },
            }
        expect(response.code).to eq("200")
        pa = PostActionType.find_by(id: 8)
        expect(pa.reviewable_priority).to eq(Reviewable.priorities[:high])
        expect(pa.score_bonus).to eq(10.0)
      end
    end
  end

  describe "#destroy" do
    context "when anonymous" do
      it "denies deleting" do
        delete "/review/123"
        expect(response.code).to eq("403")
      end
    end

    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      fab!(:user)

      it "returns 404 if the reviewable doesn't exist" do
        sign_in(user)
        delete "/review/1234.json"
        expect(response.code).to eq("404")
      end

      it "returns 404 if the user can't see the reviewable" do
        sign_in(user)
        queued_post = Fabricate(:reviewable_queued_post)
        delete "/review/#{queued_post.id}.json"
        expect(response.code).to eq("404")
      end

      it "returns 200 if the user can delete the reviewable" do
        sign_in(user)
        queued_post = Fabricate(:reviewable_queued_post, target_created_by: user)
        delete "/review/#{queued_post.id}.json"
        expect(response.code).to eq("200")
        expect(queued_post.reload).to be_deleted
      end

      it "returns 200 if the user can delete their queued topic" do
        sign_in(user)
        queued_topic = Fabricate(:reviewable_queued_post_topic, target_created_by: user)

        delete "/review/#{queued_topic.id}.json"

        expect(response.code).to eq("200")
        expect(queued_topic.reload).to be_deleted
      end

      it "denies attempts to destroy unowned reviewables" do
        sign_in(admin)
        queued_post = Fabricate(:reviewable_queued_post, target_created_by: user)
        delete "/review/#{queued_post.id}.json"
        expect(response.status).to eq(404)
        # Reviewable is not deleted because request is not via API
        expect(queued_post.reload).to be_present
      end

      it "denies staff attempts to destroy another user's queued topic" do
        sign_in(admin)
        queued_topic = Fabricate(:reviewable_queued_post_topic, target_created_by: user)

        delete "/review/#{queued_topic.id}.json"

        expect(response.status).to eq(404)
        expect(queued_topic.reload).to be_present
      end

      it "returns 403 if the user tries to delete their rejected queued post" do
        sign_in(user)
        queued_post = Fabricate(:reviewable_queued_post, target_created_by: user, status: :rejected)

        delete "/review/#{queued_post.id}.json"

        expect(response.status).to eq(403)
        expect(queued_post.reload).to be_rejected
      end

      it "returns 409 if the queued post is rejected while the user deletes it" do
        sign_in(user)
        queued_post = Fabricate(:reviewable_queued_post, target_created_by: user)
        stale_queued_post = Reviewable.find(queued_post.id)
        queued_post.perform(admin, :reject_post)
        Reviewable.stubs(:find_by_flagger_or_queued_post_creator).returns(stale_queued_post)

        delete "/review/#{queued_post.id}.json"

        expect(response.status).to eq(409)
        expect(queued_post.reload).to be_rejected
      end

      describe "via API" do
        it "admin can target another user with `username` param" do
          api_key = Fabricate(:api_key, user: admin).key
          queued_post = Fabricate(:reviewable_queued_post, target_created_by: user)

          delete "/review/#{queued_post.id}.json",
                 params: {
                   username: user.username,
                 },
                 headers: {
                   HTTP_API_USERNAME: admin.username,
                   HTTP_API_KEY: api_key,
                 }

          expect(response.status).to eq(200)
          expect(queued_post.reload).to be_deleted
        end

        it "admin acts on self when `username` param is absent" do
          api_key = Fabricate(:api_key, user: admin).key
          queued_post = Fabricate(:reviewable_queued_post, target_created_by: admin)

          delete "/review/#{queued_post.id}.json",
                 headers: {
                   HTTP_API_USERNAME: admin.username,
                   HTTP_API_KEY: api_key,
                 }

          expect(response.status).to eq(200)
          expect(queued_post.reload).to be_deleted
        end

        it "non-admin gets 403 when passing `username` to target another user" do
          other_user = Fabricate(:user)
          api_key = Fabricate(:api_key, user: user).key
          queued_post = Fabricate(:reviewable_queued_post, target_created_by: other_user)

          delete "/review/#{queued_post.id}.json",
                 params: {
                   username: other_user.username,
                 },
                 headers: {
                   HTTP_API_USERNAME: user.username,
                   HTTP_API_KEY: api_key,
                 }

          expect(response.status).to eq(403)
          expect(queued_post.reload).to be_present
        end

        it "non-admin acts on self when `username` param is absent" do
          api_key = Fabricate(:api_key, user: user).key
          queued_post = Fabricate(:reviewable_queued_post, target_created_by: user)

          delete "/review/#{queued_post.id}.json",
                 headers: {
                   HTTP_API_USERNAME: user.username,
                   HTTP_API_KEY: api_key,
                 }

          expect(response.status).to eq(200)
          expect(queued_post.reload).to be_deleted
        end

        it "admin gets 403 when targeting a rejected queued post" do
          api_key = Fabricate(:api_key, user: admin).key
          queued_post =
            Fabricate(:reviewable_queued_post, target_created_by: user, status: :rejected)

          delete "/review/#{queued_post.id}.json",
                 params: {
                   username: user.username,
                 },
                 headers: {
                   HTTP_API_USERNAME: admin.username,
                   HTTP_API_KEY: api_key,
                 }

          expect(response.status).to eq(403)
          expect(queued_post.reload).to be_rejected
        end
      end
    end
  end

  describe "#count" do
    context "when anonymous" do
      it "denies count" do
        get "/review/count.json"
        expect(response.code).to eq("403")
      end
    end

    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      fab!(:admin)

      before { sign_in(admin) }

      it "returns the number of reviewables" do
        get "/review/count.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["count"]).to eq(0)

        Fabricate(:reviewable_queued_post)

        get "/review/count.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["count"]).to eq(1)
      end
    end
  end

  describe "#user_menu_list" do
    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      it "renders each reviewable using its basic serializers" do
        reviewable_user = Fabricate(:reviewable_user, payload: { username: "someb0dy" })
        reviewable_flagged_post = Fabricate(:reviewable_flagged_post)
        reviewable_queued_post = Fabricate(:reviewable_queued_post)

        queries = track_sql_queries { get "/review/user-menu-list.json" }
        expect(response.status).to eq(200)
        expect(queries.grep(/FROM "reviewable_(scores|notes|histories)"/)).to be_empty

        reviewables = response.parsed_body["reviewables"]

        reviewable_queued_post_json = reviewables.find { |r| r["id"] == reviewable_queued_post.id }
        expect(reviewable_queued_post_json["is_new_topic"]).to eq(false)
        expect(reviewable_queued_post_json["topic_fancy_title"]).to eq(
          reviewable_queued_post.topic.fancy_title,
        )

        reviewable_flagged_post_json =
          reviewables.find { |r| r["id"] == reviewable_flagged_post.id }
        expect(reviewable_flagged_post_json["post_number"]).to eq(
          reviewable_flagged_post.post.post_number,
        )
        expect(reviewable_flagged_post_json["topic_fancy_title"]).to eq(
          reviewable_flagged_post.topic.fancy_title,
        )

        reviewable_user_json = reviewables.find { |r| r["id"] == reviewable_user.id }
        expect(reviewable_user_json["username"]).to eq("someb0dy")
      end

      it "returns JSON containing basic information of reviewables" do
        reviewable = Fabricate(:reviewable)
        get "/review/user-menu-list.json"
        expect(response.status).to eq(200)
        reviewables = response.parsed_body["reviewables"]
        expect(reviewables.size).to eq(1)
        expect(reviewables[0]["flagger_username"]).to eq(reviewable.created_by.username)
        expect(reviewables[0]["id"]).to eq(reviewable.id)
        expect(reviewables[0]["type"]).to eq(reviewable.type)
        expect(reviewables[0]["pending"]).to eq(true)
      end

      it "responds with current user's reviewables count" do
        _reviewable = Fabricate(:reviewable)

        get "/review/user-menu-list.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["reviewables"].length).to eq(1)
        expect(response.parsed_body["reviewable_count"]).to eq(1)
      end

      it "responds with pending reviewables only" do
        Fabricate(:reviewable, status: Reviewable.statuses[:approved])
        pending1 = Fabricate(:reviewable, status: Reviewable.statuses[:pending])
        Fabricate(:reviewable, status: Reviewable.statuses[:approved])
        pending2 = Fabricate(:reviewable, status: Reviewable.statuses[:pending])
        get "/review/user-menu-list.json"
        expect(response.status).to eq(200)
        reviewables = response.parsed_body["reviewables"]
        expect(reviewables.map { |r| r["id"] }).to eq([pending2.id, pending1.id])
      end
    end
  end

  describe "#show" do
    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      context "with category moderator tag visibility" do
        fab!(:category)
        fab!(:mod_group, :group)
        fab!(:cat_mod) { Fabricate(:user, trust_level: TrustLevel[2]) }
        fab!(:public_tag) { Fabricate(:tag, name: "show-queue-public") }
        fab!(:staff_tag) { Fabricate(:tag, name: "show-queue-staff") }
        fab!(:private_cat_tag) { Fabricate(:tag, name: "show-queue-private-cat") }
        fab!(:synonym_of_hidden) { Fabricate(:tag, name: "show-queue-syn", target_tag: staff_tag) }

        before do
          SiteSetting.tagging_enabled = true
          SiteSetting.enable_category_group_moderation = true
          mod_group.add(cat_mod)
          Fabricate(:category_moderation_group, category:, group: mod_group)
          Fabricate(
            :tag_group,
            permissions: {
              "staff" => TagGroupPermission.permission_types[:full],
            },
            tags: [staff_tag],
          )
          CategoryTagGroup.create!(
            category: Fabricate(:private_category, group: Fabricate(:group)),
            tag_group: Fabricate(:tag_group, tags: [private_cat_tag]),
          )
          sign_in(cat_mod)
        end

        it "omits restricted topic_tags for a category moderator" do
          topic = Fabricate(:topic, category:, tags: [public_tag, staff_tag, private_cat_tag])
          flagged =
            ReviewableFlaggedPost.needs_review!(
              target: Fabricate(:post, topic:),
              created_by: Discourse.system_user,
              reviewable_by_moderator: true,
            )

          get "/review/#{flagged.id}.json"

          expect(response.status).to eq(200)
          tag_names =
            response.parsed_body.dig("reviewable", "topic_tags").map { |tag_data| tag_data["name"] }
          expect(tag_names).to eq([public_tag.name])
        end

        it "omits restricted payload tags on a queued topic for a category moderator" do
          queued =
            Fabricate(
              :reviewable_queued_post_topic,
              category:,
              payload: {
                "raw" => "Queued post body.",
                "title" => "Queued topic title",
                "tags" => [
                  public_tag.name,
                  "brand-new-proposal",
                  staff_tag.name,
                  private_cat_tag.name,
                  synonym_of_hidden.name,
                ],
              },
            )

          get "/review/#{queued.id}.json"

          expect(response.status).to eq(200)
          expect(response.parsed_body.dig("reviewable", "payload", "tags")).to contain_exactly(
            public_tag.name,
            "brand-new-proposal",
          )
        end
      end

      context "when dsa_reporting_enabled is enabled" do
        fab!(:reviewable, :reviewable_flagged_post)
        fab!(:statement) { Fabricate(:dsa_statement_of_record, reviewable_id: reviewable.id) }

        before do
          sign_in(Fabricate(:moderator))
          enable_dsa_reporting(
            community_rules: [
              { ground: "Terms, section 3", explanation: "Personal attacks are prohibited." },
            ],
          )
        end

        it "includes pending statement IDs and shared classification options for a flagged post" do
          get "/review/#{reviewable.id}.json"

          expect(response.parsed_body["reviewable"]["dsa_classification"]).to eq(
            "statement_ids" => [statement.id],
          )

          options = response.parsed_body["extras"]["dsa_classification"]
          expect(options["community_rules"]).to eq(
            [
              {
                "id" => DsaStatementOfRecord.community_rules.first["id"],
                "ground" => "Terms, section 3",
                "explanation" => "Personal attacks are prohibited.",
              },
            ],
          )
          expect(options["categories"]).to include(
            "id" => "STATEMENT_CATEGORY_ILLEGAL_OR_HARMFUL_SPEECH",
            "name" => "Illegal or harmful speech",
          )
        end

        it "omits classification for an existing site without community rules" do
          SiteSetting.stubs(:dsa_community_rules).returns("[]")

          get "/review/#{reviewable.id}.json"

          expect(response.parsed_body["reviewable"]).not_to have_key("dsa_classification")
        end

        it "omits classification when dsa_reporting_enabled is disabled" do
          SiteSetting.dsa_reporting_enabled = false

          get "/review/#{reviewable.id}.json"

          expect(response.parsed_body["reviewable"]).not_to have_key("dsa_classification")
        end
      end

      context "with basics" do
        fab!(:reviewable)
        before { sign_in(Fabricate(:moderator)) }

        it "returns the reviewable as json" do
          get "/review/#{reviewable.id}.json"
          expect(response.code).to eq("200")

          json = response.parsed_body
          expect(json["reviewable"]["id"]).to eq(reviewable.id)
        end

        it "returns 404 for a missing reviewable" do
          get "/review/123456789.json"
          expect(response.code).to eq("404")
        end
      end

      context "with conversation" do
        fab!(:post)
        fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
        fab!(:admin)
        let(:result) { PostActionCreator.notify_moderators(user, post, "this is the first post") }
        let(:reviewable) { result.reviewable }

        before do
          PostCreator.create(
            admin,
            topic_id: result.reviewable_score.meta_topic_id,
            raw: "this is the second post",
          )
          PostCreator.create(
            admin,
            topic_id: result.reviewable_score.meta_topic_id,
            raw: "this is the third post",
          )
        end

        it "returns the conversation" do
          get "/review/#{reviewable.id}.json"
          expect(response.code).to eq("200")
          json = response.parsed_body

          score = json["reviewable_scores"][0]
          conversation_id = score["reviewable_conversation_id"]

          conversation = json["reviewable_conversations"].find { |c| c["id"] == conversation_id }
          expect(conversation).to be_present
          expect(conversation["has_more"]).to eq(true)
          expect(conversation["permalink"]).to be_present

          reply =
            json["conversation_posts"].find do |cp|
              cp["id"] == conversation["conversation_post_ids"][0]
            end
          expect(reply["excerpt"]).to be_present
          expect(reply["user_id"]).to eq(user.id)

          reply =
            json["conversation_posts"].find do |cp|
              cp["id"] == conversation["conversation_post_ids"][1]
            end
          expect(reply["excerpt"]).to be_present
          expect(reply["user_id"]).to eq(admin.id)
        end
      end

      context "when a category moderator cannot see the flag's PM topic" do
        subject(:show_reviewable) { get "/review/#{reviewable.id}.json" }

        fab!(:post)
        fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
        fab!(:category_moderator, :user)
        fab!(:group)
        fab!(:category_moderation_group) do
          Fabricate(:category_moderation_group, category: post.topic.category, group:)
        end

        let(:flag_reason) { "this is the flag reason" }
        let(:result) { PostActionCreator.notify_moderators(user, post, flag_reason) }
        let(:reviewable) { result.reviewable }
        let(:reviewable_score) { result.reviewable_score }
        let(:meta_topic) { reviewable_score.meta_topic }

        let(:response_body) { response.parsed_body }
        let(:serialized_score) { response_body["reviewable_scores"].first }
        let(:conversation_id) { serialized_score["reviewable_conversation_id"] }
        let(:conversation) do
          response_body["reviewable_conversations"].find { |convo| convo["id"] == conversation_id }
        end
        let(:flagger_post) do
          response_body["conversation_posts"].find do |convo_post|
            convo_post["id"] == conversation["conversation_post_ids"].first
          end
        end

        before do
          SiteSetting.enable_category_group_moderation = false
          reviewable_score
          SiteSetting.enable_category_group_moderation = true
          group.add(category_moderator)
          sign_in(category_moderator)
        end

        it "cannot see the flag's PM topic directly" do
          expect(category_moderator.guardian.can_see_topic?(meta_topic)).to eq(false)
        end

        context "when the conversation belongs to the flag being reviewed" do
          it "returns the notify moderators conversation" do
            show_reviewable

            expect(response.code).to eq("200")
            expect(conversation_id).to eq(meta_topic.id)
            expect(conversation).to be_present
            expect(flagger_post).to include(
              "user_id" => user.id,
              "excerpt" => a_string_including(flag_reason),
            )
          end
        end

        context "when the score points at an unrelated notify_moderators message" do
          let(:unrelated_flag_reason) { "unrelated flag reason" }
          let(:unrelated_post) { Fabricate(:post) }
          let(:unrelated_result) do
            PostActionCreator.notify_moderators(user, unrelated_post, unrelated_flag_reason)
          end

          before do
            SiteSetting.enable_category_group_moderation = false
            reviewable_score.update!(meta_topic: unrelated_result.reviewable_score.meta_topic)
            SiteSetting.enable_category_group_moderation = true
          end

          it "does not return the conversation" do
            show_reviewable

            expect(response.code).to eq("200")
            expect(conversation_id).to be_blank
            expect(response_body["reviewable_conversations"]).to be_blank
            expect(response_body["conversation_posts"]).to be_blank
            expect(response.body).not_to include(unrelated_flag_reason)
          end
        end
      end

      context "with a category moderator and a trashed target" do
        fab!(:post1, :post)
        fab!(:reviewable) do
          Fabricate(
            :reviewable,
            target_id: post1.id,
            target_type: "Post",
            topic: post1.topic,
            type: "ReviewableFlaggedPost",
            category: post1.topic.category,
          )
        end
        fab!(:group_user)

        before do
          SiteSetting.enable_category_group_moderation = true
          Fabricate(
            :category_moderation_group,
            category: post1.topic.category,
            group: group_user.group,
          )
          sign_in(group_user.user)
        end

        it "returns the trashed content" do
          post1.trash!
          post1.topic.trash!

          get "/review/#{reviewable.id}.json"

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["reviewable"]).to include(
            "raw" => post1.raw,
            "cooked" => post1.cooked,
            "deleted_at" => be_present,
          )

          post1.delete
          get "/review/#{reviewable.id}.json"

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["reviewable"]["blank_post"]).to eq(true)
        end

        it "returns 404 for an inaccessible whisper" do
          post1.update_column(:post_type, Post.types[:whisper])

          get "/review/#{reviewable.id}.json"

          expect(response).to have_http_status(:not_found)
        end
      end

      context "with an inaccessible conversation" do
        it "does not serialize the deleted conversation of a deleted target" do
          SiteSetting.enable_category_group_moderation = true

          category = Fabricate(:category)
          group_user = Fabricate(:group_user)
          Fabricate(:category_moderation_group, category: category, group: group_user.group)

          flagger = Fabricate(:user, refresh_auto_groups: true)
          topic = Fabricate(:topic, category: category)
          post = Fabricate(:post, topic: topic)
          meta_post =
            PostCreator.create!(
              flagger,
              archetype: Archetype.private_message,
              subtype: TopicSubtype.notify_moderators,
              target_group_names: [Group[:moderators].name],
              title: "A hidden flag conversation",
              raw: "Sensitive flag reason for moderators only",
            )
          reviewable =
            ReviewableFlaggedPost.needs_review!(
              created_by: flagger,
              target: post,
              topic: topic,
              reviewable_by_moderator: true,
            )
          reviewable_score =
            reviewable.add_score(
              flagger,
              ReviewableScore.types[:notify_moderators],
              meta_topic_id: meta_post.topic_id,
            )

          expect(Guardian.new(group_user.user).can_see?(meta_post.topic)).to eq(false)

          post.trash!
          meta_post.trash!
          meta_post.topic.trash!

          sign_in(group_user.user)
          get "/review/#{reviewable.id}.json"

          expect(response.code).to eq("200")
          json = response.parsed_body
          score = json["reviewable_scores"].find { |item| item["id"] == reviewable_score.id }

          expect(score).not_to have_key("reviewable_conversation_id")
          expect(json["reviewable_conversations"]).to be_blank
          expect(json["conversation_posts"]).to be_blank
          expect(response.body).not_to include(meta_post.raw)
        end
      end
    end
  end

  describe "#explain" do
    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      context "with basics" do
        fab!(:reviewable)

        before { sign_in(Fabricate(:moderator)) }

        it "returns the explanation as json" do
          get "/review/#{reviewable.id}/explain.json"
          expect(response.code).to eq("200")

          json = response.parsed_body
          expect(json["reviewable_explanation"]["id"]).to eq(reviewable.id)
          expect(json["reviewable_explanation"]["total_score"]).to eq(reviewable.score)
        end

        it "returns 404 for a missing reviewable" do
          get "/review/123456789/explain.json"
          expect(response.code).to eq("404")
        end
      end
    end
  end

  describe "#topics" do
    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      fab!(:post0, :post)
      fab!(:post1) { Fabricate(:post, topic: post0.topic) }
      fab!(:post2, :post)
      fab!(:user0) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:user1) { Fabricate(:user, refresh_auto_groups: true) }

      it "returns empty json for no reviewables" do
        get "/review/topics.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        expect(json["reviewable_topics"]).to be_blank
      end

      it "includes claimed information" do
        SiteSetting.reviewable_claiming = "optional"
        PostActionCreator.spam(user0, post0)
        moderator = Fabricate(:moderator)
        claim = ReviewableClaimedTopic.create!(user: moderator, topic: post0.topic)

        get "/review/topics.json"
        expect(response.code).to eq("200")
        json = response.parsed_body
        json_topic = json["reviewable_topics"].find { |rt| rt["id"] == post0.topic_id }
        expect(json_topic["claimed_by_id"]).to eq(claim.id)

        json_claim = json["claimed_bies"].find { |c| c["id"] == claim.id }
        expect(json_claim["user_id"]).to eq(moderator.id)

        json_user = json["users"].find { |u| u["id"] == json_claim["user_id"] }
        expect(json_user).to be_present
      end

      it "returns json listing the topics" do
        PostActionCreator.spam(user0, post0)
        PostActionCreator.off_topic(user0, post1)
        PostActionCreator.spam(user0, post2)
        PostActionCreator.spam(user1, post2)

        get "/review/topics.json"
        expect(response.code).to eq("200")

        json = response.parsed_body
        expect(json["reviewable_topics"]).to be_present

        json_topic = json["reviewable_topics"].find { |rt| rt["id"] == post0.topic_id }
        expect(json_topic["stats"]["count"]).to eq(2)
        expect(json_topic["stats"]["unique_users"]).to eq(1)

        json_topic = json["reviewable_topics"].find { |rt| rt["id"] == post2.topic_id }
        expect(json_topic["stats"]["count"]).to eq(2)
        expect(json_topic["stats"]["unique_users"]).to eq(2)
      end
    end
  end

  describe "#update" do
    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      fab!(:reviewable)
      fab!(:reviewable_post, :reviewable_queued_post)
      fab!(:reviewable_topic, :reviewable_queued_post_topic)
      fab!(:moderator)
      fab!(:reviewable_approved_post) do
        Fabricate(:reviewable_queued_post, status: Reviewable.statuses[:approved])
      end

      before { sign_in(moderator) }

      it "returns 404 when the reviewable does not exist" do
        put "/review/12345.json?version=0"
        expect(response.code).to eq("404")
      end

      it "returns access denied if there are no editable fields" do
        put(
          "/review/#{reviewable.id}.json?version=#{reviewable.version}",
          params: {
            reviewable: {
              field: "value",
            },
          },
        )
        expect(response.code).to eq("403")
      end

      it "returns access denied if you try to update a field that doesn't exist" do
        put(
          "/review/#{reviewable_post.id}.json?version=#{reviewable_post.version}",
          params: {
            reviewable: {
              field: "value",
            },
          },
        )
        expect(response.code).to eq("403")
      end

      it "requires a version parameter" do
        put "/review/#{reviewable_post.id}.json"
        expect(response.code).to eq("422")
      end

      it "fails if there is a version conflict" do
        put "/review/#{reviewable_post.id}.json?version=#{reviewable_post.version + 2}",
            params: {
              reviewable: {
                payload: {
                  raw: "new raw content",
                },
              },
            }

        expect(response.code).to eq("409")
      end

      it "returns escaped content when an edited queued post cannot be cooked" do
        raw = "An <em>updated</em> post & discussion"
        PrettyText.stubs(:cook).with(raw).raises(ArgumentError, "Cooking failed")
        Discourse.expects(:warn_exception).with(
          instance_of(ArgumentError),
          message: "Failed to cook queued post #{reviewable_post.id}",
        )

        put "/review/#{reviewable_post.id}.json?version=#{reviewable_post.version}",
            params: {
              reviewable: {
                payload: {
                  raw: raw,
                },
              },
            }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["cooked"]).to eq(
          "<pre>An &lt;em&gt;updated&lt;/em&gt; post &amp; discussion</pre>",
        )
        expect(reviewable_post.reload.payload["raw"]).to eq(raw)
      end

      it "allows you to update a queued post" do
        put "/review/#{reviewable_post.id}.json?version=#{reviewable_post.version}",
            params: {
              reviewable: {
                payload: {
                  raw: "new raw content",
                },
              },
            }

        expect(response.code).to eq("200")
        reviewable_post.reload
        expect(reviewable_post.payload["raw"]).to eq("new raw content")

        history =
          ReviewableHistory.find_by(
            reviewable_id: reviewable_post.id,
            created_by_id: moderator.id,
            reviewable_history_type: ReviewableHistory.types[:edited],
          )
        expect(history).to be_present

        json = response.parsed_body
        expect(json["payload"]["raw"]).to eq("new raw content")
        expect(json["version"] > 0).to eq(true)
      end

      it "prevents you from updating an approved post" do
        put "/review/#{reviewable_approved_post.id}.json?version=#{reviewable_approved_post.version}",
            params: {
              reviewable: {
                payload: {
                  raw: "new raw content",
                },
              },
            }

        expect(response.code).to eq("403")
      end

      it "allows you to update a queued post (for new topic)" do
        new_category_id = Fabricate(:category).id

        put "/review/#{reviewable_topic.id}.json?version=#{reviewable_topic.version}",
            params: {
              reviewable: {
                payload: {
                  raw: "new topic op",
                  title: "new topic title",
                  tags: %w[t2 t3 t1],
                },
                category_id: new_category_id,
              },
            }

        expect(response.code).to eq("200")
        reviewable_topic.reload
        expect(reviewable_topic.payload["raw"]).to eq("new topic op")
        expect(reviewable_topic.payload["title"]).to eq("new topic title")
        expect(reviewable_topic.payload["extra"]).to eq("some extra data")
        expect(reviewable_topic.payload["tags"]).to eq(%w[t2 t3 t1])
        expect(reviewable_topic.category_id).to eq(new_category_id)

        json = response.parsed_body
        expect(json["payload"]["raw"]).to eq("new topic op")
        expect(json["payload"]["title"]).to eq("new topic title")
        expect(json["payload"]["extra"]).to be_blank
        expect(json["category_id"]).to eq(new_category_id.to_s)
      end

      it "does not let a moderator move a queued topic to a category they cannot see" do
        original_category_id = reviewable_topic.category_id
        private_category = Fabricate(:private_category, group: Fabricate(:group))

        put "/review/#{reviewable_topic.id}.json?version=#{reviewable_topic.version}",
            params: {
              reviewable: {
                category_id: private_category.id,
              },
            }

        expect(response.code).to eq("403")
        expect(reviewable_topic.reload.category_id).to eq(original_category_id)
      end

      context "with category moderator tag permissions" do
        fab!(:category)
        fab!(:author_group, :group)
        fab!(:mod_group, :group)
        fab!(:author) { Fabricate(:user, trust_level: TrustLevel[2]) }
        fab!(:cat_mod) { Fabricate(:user, trust_level: TrustLevel[2]) }
        fab!(:public_tag) { Fabricate(:tag, name: "req-queue-public") }
        fab!(:author_only_tag) { Fabricate(:tag, name: "req-queue-author-only") }

        before do
          SiteSetting.tagging_enabled = true
          SiteSetting.enable_category_group_moderation = true
          SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
          author_group.add(author)
          mod_group.add(cat_mod)
          Fabricate(:category_moderation_group, category:, group: mod_group)
          Fabricate(
            :tag_group,
            permissions: {
              author_group.id => TagGroupPermission.permission_types[:full],
            },
            tags: [author_only_tag],
          )
          sign_in(cat_mod)
        end

        it "returns 422 without leaking the tag name when a category moderator adds a hidden tag by id" do
          queued =
            Fabricate(
              :reviewable_queued_post_topic,
              category:,
              target_created_by: author,
              payload: {
                "raw" => "Queued post body.",
                "title" => "Queued topic title",
                "tags" => [],
              },
            )

          put "/review/#{queued.id}.json?version=#{queued.version}",
              params: {
                reviewable: {
                  payload: {
                    tags: [{ id: author_only_tag.id }],
                  },
                },
              }

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.body).not_to include(author_only_tag.name)
          expect(queued.reload.payload["tags"]).to eq([])
        end

        it "preserves hidden author tags without returning them in the response" do
          queued =
            Fabricate(
              :reviewable_queued_post_topic,
              category:,
              target_created_by: author,
              payload: {
                "raw" => "Queued post body.",
                "title" => "Queued topic title",
                "tags" => [author_only_tag.name],
              },
            )

          put "/review/#{queued.id}.json?version=#{queued.version}",
              params: {
                reviewable: {
                  payload: {
                    tags: [public_tag.name],
                  },
                },
              }

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.dig("payload", "tags")).to eq([public_tag.name])
          expect(queued.reload.payload["tags"]).to contain_exactly(
            author_only_tag.name,
            public_tag.name,
          )
        end

        it "preserves private category tags without returning them in the response" do
          private_cat_tag = Fabricate(:tag, name: "req-queue-private-cat")
          CategoryTagGroup.create!(
            category: Fabricate(:private_category, group: Fabricate(:group)),
            tag_group: Fabricate(:tag_group, tags: [private_cat_tag]),
          )
          queued =
            Fabricate(
              :reviewable_queued_post_topic,
              category:,
              target_created_by: author,
              payload: {
                "raw" => "Queued post body.",
                "title" => "Queued topic title",
                "tags" => [private_cat_tag.name],
              },
            )

          put "/review/#{queued.id}.json?version=#{queued.version}",
              params: {
                reviewable: {
                  payload: {
                    tags: [public_tag.name],
                  },
                },
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body.dig("payload", "tags")).to eq([public_tag.name])
          expect(queued.reload.payload["tags"]).to contain_exactly(
            private_cat_tag.name,
            public_tag.name,
          )
        end
      end
    end
  end

  describe "#scrub" do
    context "when logged in" do
      fab!(:admin)

      before { sign_in(admin) }

      let(:user) { Fabricate(:user).tap(&:activate) }
      let(:reviewable) { ReviewableUser.find_by(target: user) }

      before do
        Jobs.run_immediately!
        SiteSetting.must_approve_users = true
      end

      def reject_user(reviewable = self.reviewable)
        put "/review/#{reviewable.id}/perform/delete_user.json?version=#{reviewable.version}"
        expect(response.status).to eq(200)
      end

      it "only allows admins to scrub reviewables" do
        sign_in(Fabricate(:moderator))
        reject_user

        put "/review/#{reviewable.id}/scrub.json?reason=spam"
        expect(response.status).to eq(403)

        sign_in(admin)
        put "/review/#{reviewable.id}/scrub.json?reason=spam"
        expect(response.status).to eq(200)
      end

      it "only scrubs the deletion audit record for the requested reviewable" do
        wildcard_user = Fabricate(:user, username: "scrub_user").tap(&:activate)
        matching_user = Fabricate(:user, username: "scrubXuser").tap(&:activate)
        wildcard_reviewable = ReviewableUser.find_by(target: wildcard_user)
        matching_reviewable = ReviewableUser.find_by(target: matching_user)

        sign_in(admin)
        reject_user(wildcard_reviewable)
        reject_user(matching_reviewable)

        wildcard_history =
          UserHistory.find_by!(
            action: UserHistory.actions[:delete_user],
            reviewable_id: wildcard_reviewable.id,
          )
        matching_history =
          UserHistory.find_by!(
            action: UserHistory.actions[:delete_user],
            reviewable_id: matching_reviewable.id,
          )

        put "/review/#{wildcard_reviewable.id}/scrub.json", params: { reason: "privacy request" }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq("success" => "OK")
        expect(wildcard_history.reload.details).not_to include(wildcard_user.username)
        expect(wildcard_history.ip_address).to be_blank
        expect(matching_history.reload.details).to include(matching_user.username)
        expect(matching_history.ip_address).not_to be_blank
      end

      it "scrubs only the matching user's deletion record when records have no reviewable" do
        wildcard_user = Fabricate(:user, username: "scrub_user").tap(&:activate)
        matching_user = Fabricate(:user, username: "scrubXuser").tap(&:activate)
        wildcard_reviewable = ReviewableUser.find_by(target: wildcard_user)
        matching_reviewable = ReviewableUser.find_by(target: matching_user)

        sign_in(admin)
        reject_user(wildcard_reviewable)
        reject_user(matching_reviewable)

        # Deletion records logged before user histories tracked reviewables have no reviewable_id.
        histories = UserHistory.where(action: UserHistory.actions[:delete_user])
        histories.update_all(reviewable_id: nil)
        wildcard_history = histories.find_by!("details LIKE ?", "id: #{wildcard_user.id}\n%")
        matching_history = histories.find_by!("details LIKE ?", "id: #{matching_user.id}\n%")

        put "/review/#{wildcard_reviewable.id}/scrub.json", params: { reason: "privacy request" }

        expect(response.status).to eq(200)
        expect(wildcard_history.reload.details).not_to include(wildcard_user.username)
        expect(wildcard_history.ip_address).to be_blank
        expect(matching_history.reload.details).to include(matching_user.username)
        expect(matching_history.ip_address).not_to be_blank
      end

      it "scrubs the deletion record when the user was deleted from another reviewable" do
        suspect = Fabricate(:user, refresh_auto_groups: true)
        account_reviewable =
          ReviewableUser.needs_review!(
            target: suspect,
            created_by: Discourse.system_user,
            reviewable_by_moderator: true,
            payload: ReviewableUser.payload_for(suspect),
          )
        flag_reviewable =
          PostActionCreator.spam(
            Fabricate(:user, refresh_auto_groups: true),
            Fabricate(:post, user: suspect),
          ).reviewable

        sign_in(admin)
        put "/review/#{flag_reviewable.id}/perform/delete_user.json?version=#{flag_reviewable.version}"
        expect(response.status).to eq(200)
        expect(account_reviewable.reload).to be_rejected

        history =
          UserHistory.find_by!(
            action: UserHistory.actions[:delete_user],
            reviewable_id: flag_reviewable.id,
          )

        put "/review/#{account_reviewable.id}/scrub.json", params: { reason: "privacy request" }

        expect(response.status).to eq(200)
        expect(history.reload.details).not_to include(suspect.username)
        expect(history.ip_address).to be_blank
      end

      it "doesn't allow scrubbing of reviewables that haven't been rejected" do
        sign_in(admin)
        put "/review/#{reviewable.id}/scrub.json?reason=spam"
        expect(response.status).to eq(404)
      end

      it "doesn't allow scrubbing of reviewables that don't exist" do
        sign_in(admin)
        put "/review/123456789/scrub.json?reason=spam"
        expect(response.status).to eq(404)
      end

      it "doesn't allow scrubbing of reviewables that aren't scrubbable" do
        reviewable = Fabricate(:reviewable)
        expect(Reviewable.scrubbable_types).not_to include(reviewable.type)

        sign_in(admin)
        put "/review/#{reviewable.id}/scrub.json?reason=spam"
        expect(response.status).to eq(404)
      end

      it "doesn't allow scrubbing of reviewables that have already been scrubbed" do
        sign_in(admin)
        reject_user

        put "/review/#{reviewable.id}/scrub.json?reason=spam"
        expect(response.status).to eq(200)

        put "/review/#{reviewable.id}/scrub.json?reason=spam"
        expect(response.status).to eq(403)
      end

      it "allows scrubbing of rejected reviewables whose user couldn't be deleted" do
        Fabricate(:post, user: user)

        sign_in(admin)
        reject_user
        expect(User.exists?(user.id)).to eq(true)

        put "/review/#{reviewable.id}/scrub.json?reason=spam"
        expect(response.status).to eq(200)
      end
    end
  end
end
