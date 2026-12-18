# frozen_string_literal: true

RSpec.describe PublishedPagesController do
  fab!(:published_page)
  fab!(:admin)
  fab!(:user)
  fab!(:user2, :user)

  context "when enabled" do
    before { SiteSetting.enable_page_publishing = true }

    context "when checking slug availability" do
      it "returns 403 for anonymous users" do
        get "/pub/check-slug.json?slug=cool-slug-man"
        expect(response.status).to eq(403)
      end

      it "returns 403 for regular users" do
        sign_in(user)
        get "/pub/check-slug.json?slug=cool-slug-man"
        expect(response.status).to eq(403)
      end

      context "as a staff member" do
        before { sign_in(admin) }

        it "returns true for a new slug" do
          get "/pub/check-slug.json?slug=cool-slug-man"
          expect(response).to be_successful
          expect(response.parsed_body["valid_slug"]).to eq(true)
        end

        it "returns true for a new slug with whitespace" do
          get "/pub/check-slug.json?slug=cool-slug-man%20"
          expect(response).to be_successful
          expect(response.parsed_body["valid_slug"]).to eq(true)
        end

        it "returns false for an empty value" do
          get "/pub/check-slug.json?slug="
          expect(response).to be_successful
          expect(response.parsed_body["valid_slug"]).to eq(false)
          expect(response.parsed_body["reason"]).to be_present
        end

        it "returns false for a reserved value" do
          get "/pub/check-slug.json", params: { slug: "check-slug" }
          expect(response).to be_successful
          expect(response.parsed_body["valid_slug"]).to eq(false)
          expect(response.parsed_body["reason"]).to be_present
        end
      end
    end

    describe "#show" do
      it "preserves a published page URL after eligible author withdrawal and recovery" do
        author = Fabricate(:user, refresh_auto_groups: true)
        group = Fabricate(:group)
        group.add(author)

        SiteSetting.immediately_delete_own_posts_and_topics_allowed_groups = group.id.to_s
        SiteSetting.delete_removed_posts_after = 24

        original_content = "Original published content for author withdrawal testing."
        first_post = create_post(user: author, raw: original_content)

        success, page =
          PublishedPage.publish!(admin, first_post.topic, "author-withdrawal-test", public: true)

        expect(success).to eq(true)

        get page.path
        expect(response.status).to eq(200)
        expect(response.body).to include(original_content)

        PostDestroyer.new(author, first_post.reload).destroy
        PostDestroyer.new(author, first_post.reload).recover

        get page.path
        expect(response.status).to eq(200)
        expect(response.body).to include(original_content)
        expect(PublishedPage.find_by(id: page.id)).to be_present
      end

      it "records a view" do
        sign_in(user2)
        expect do get published_page.path end.to change(TopicViewItem, :count).by(1)
      end

      it "returns 404 for a missing article" do
        get "/pub/no-article-here-no-thx"
        expect(response.status).to eq(404)
      end

      context "with private topic" do
        fab!(:group)
        fab!(:private_category) { Fabricate(:private_category, group: group) }

        before { published_page.topic.update!(category: private_category) }

        it "returns 403 for a topic you can't see" do
          get published_page.path
          expect(response.status).to eq(403)
        end

        context "when published page is public" do
          fab!(:public_published_page) do
            Fabricate(:published_page, public: true, slug: "a-public-page")
          end

          before { public_published_page.topic.update!(category: private_category) }

          it "returns 200 for a topic you can't see" do
            get public_published_page.path
            expect(response.status).to eq(200)
            expect(response.body).to include(
              %(<link rel="canonical" href="#{public_published_page.url}" />),
            )
          end
        end

        context "as an admin" do
          before { sign_in(admin) }

          it "returns 200" do
            get published_page.path
            expect(response.status).to eq(200)
          end
        end
      end

      context "when the first post is hidden" do
        let(:hidden_body) { "the flagged post body must not be served" }

        fab!(:hidden_topic) { Fabricate(:topic, user: user) }
        fab!(:hidden_first_post) do
          Fabricate(
            :post,
            topic: hidden_topic,
            user: user,
            post_number: 1,
            raw: "the flagged post body must not be served",
            cooked: "<p>the flagged post body must not be served</p>",
          )
        end
        fab!(:hidden_published_page) { Fabricate(:published_page, topic: hidden_topic) }

        it "serves the first post body while it is not hidden" do
          get hidden_published_page.path

          expect(response.status).to eq(200)
          expect(response.body).to include(hidden_body)
        end

        it "does not serve the hidden first post body to anonymous visitors" do
          hidden_first_post.hide!(PostActionType.types[:off_topic])
          expect(hidden_topic.reload.visible).to eq(false)

          get hidden_published_page.path

          expect(response.status).to eq(200)
          expect(response.body).not_to include(hidden_body)
          expect(response.body).to include(I18n.t("flagging.user_must_edit"))
        end

        it "does not serve the hidden first post body for a public page" do
          hidden_published_page.update!(public: true)
          hidden_first_post.hide!(PostActionType.types[:off_topic])

          get hidden_published_page.path

          expect(response.status).to eq(200)
          expect(response.body).not_to include(hidden_body)
        end

        it "still serves the hidden first post body to staff" do
          hidden_first_post.hide!(PostActionType.types[:off_topic])
          sign_in(admin)

          get hidden_published_page.path

          expect(response.status).to eq(200)
          expect(response.body).to include(hidden_body)
        end

        it "still serves the hidden first post body to its author" do
          hidden_first_post.hide!(PostActionType.types[:off_topic])
          sign_in(user)

          get hidden_published_page.path

          expect(response.status).to eq(200)
          expect(response.body).to include(hidden_body)
        end

        it "does not serve the hidden first post body to another logged in user" do
          hidden_first_post.hide!(PostActionType.types[:off_topic])
          sign_in(user2)

          get hidden_published_page.path

          expect(response.status).to eq(200)
          expect(response.body).not_to include(hidden_body)
        end
      end

      context "when the article is valid" do
        before do
          SiteSetting.tagging_enabled = true
          published_page.topic.tags = [Fabricate(:tag, name: "recipes")]
        end

        context "when secure uploads is enabled" do
          before do
            setup_s3
            SiteSetting.secure_uploads = true
          end

          it "returns 404" do
            get published_page.path
            expect(response.status).to eq(404)
          end
        end

        it "returns 200" do
          get published_page.path
          expect(response.status).to eq(200)
          expect(response.body).to include(
            %(<link rel="canonical" href="#{published_page.topic.url}" />),
          )
        end

        it "works even if image logos are not available" do
          SiteSetting.logo_small = ""
          get published_page.path
          expect(response.body).to include(
            "<img class=\"published-page-logo\" src=\"#{SiteSetting.logo.url}\"/>",
          )

          SiteSetting.logo = ""
          get published_page.path
          expect(response.body).not_to include("published-page-logo")
        end

        it "defines correct css classes on body" do
          get published_page.path
          expect(response.body).to include(
            "<body class=\"published-page #{published_page.slug} topic-#{published_page.topic_id} recipes uncategorized\">",
          )
        end

        it "omits hidden tags from body classes" do
          hidden_tag = Fabricate(:tag, name: "admins-only")
          hidden_tag_group =
            Fabricate(:tag_group, name: "Admins only", tag_names: [hidden_tag.name])
          hidden_tag_group.permissions = [
            [Group::AUTO_GROUPS[:admins], TagGroupPermission.permission_types[:full]],
          ]
          hidden_tag_group.save!
          published_page.topic.tags << hidden_tag

          get published_page.path

          expect(response.status).to eq(200)
          expect(response.body).to include("recipes")
          expect(response.body).not_to include(hidden_tag.name)
        end

        context "when login is required" do
          before do
            SiteSetting.login_required = true
            SiteSetting.show_published_pages_login_required = false
          end

          context "when a user is connected" do
            before { sign_in(user) }

            it "returns 200" do
              get published_page.path
              expect(response.status).to eq(200)
            end
          end

          context "with no user connected" do
            it "redirects to login page" do
              expect(get(published_page.path)).to redirect_to("/login")
            end

            context "when login required is enabled" do
              before { SiteSetting.show_published_pages_login_required = true }

              it "returns 200" do
                get published_page.path
                expect(response.status).to eq(200)
                expect(response.body).to include(
                  %(<link rel="canonical" href="#{published_page.url}" />),
                )
              end
            end
          end
        end
      end
    end

    describe "publishing" do
      fab!(:topic)

      it "returns invalid access for non-staff" do
        sign_in(user)
        put "/pub/by-topic/#{topic.id}.json", params: { published_page: { slug: "cant-do-this" } }
        expect(response.status).to eq(403)
      end

      context "with a valid staff account" do
        before { sign_in(admin) }

        it "creates the published page record" do
          put "/pub/by-topic/#{topic.id}.json", params: { published_page: { slug: "i-hate-salt" } }
          expect(response).to be_successful
          expect(response.parsed_body["published_page"]).to be_present
          expect(response.parsed_body["published_page"]["slug"]).to eq("i-hate-salt")
          expect(response.parsed_body["published_page"]["public"]).to eq(false)

          expect(
            PublishedPage.exists?(topic_id: response.parsed_body["published_page"]["id"]),
          ).to eq(true)
          expect(
            UserHistory.exists?(
              acting_user_id: admin.id,
              action: UserHistory.actions[:page_published],
              topic_id: topic.id,
            ),
          ).to be(true)
        end

        it "allows to set public field" do
          put "/pub/by-topic/#{topic.id}.json",
              params: {
                published_page: {
                  slug: "i-hate-salt",
                  public: true,
                },
              }
          expect(response).to be_successful
          expect(response.parsed_body["published_page"]).to be_present
          expect(response.parsed_body["published_page"]["slug"]).to eq("i-hate-salt")
          expect(response.parsed_body["published_page"]["public"]).to eq(true)

          expect(
            PublishedPage.exists?(topic_id: response.parsed_body["published_page"]["id"]),
          ).to eq(true)
        end

        it "returns an error if the slug is already taken" do
          PublishedPage.create!(slug: "i-hate-salt", topic: Fabricate(:topic))
          put "/pub/by-topic/#{topic.id}.json", params: { published_page: { slug: "i-hate-salt" } }
          expect(response).not_to be_successful
          expect(response.parsed_body["errors"]).to eq(["Slug has already been taken"])
        end

        it "returns an error if the topic already has been published" do
          PublishedPage.create!(slug: "already-done-pal", topic: topic)
          put "/pub/by-topic/#{topic.id}.json", params: { published_page: { slug: "i-hate-salt" } }
          expect(response).to be_successful
          expect(PublishedPage.exists?(topic_id: topic.id)).to eq(true)
        end
      end
    end

    describe "#destroy" do
      it "returns invalid access for non-staff" do
        sign_in(user)
        delete "/pub/by-topic/#{published_page.topic_id}.json"
        expect(response.status).to eq(403)
      end

      context "with a valid staff account" do
        before { sign_in(admin) }

        it "deletes the record" do
          topic_id = published_page.topic_id

          delete "/pub/by-topic/#{topic_id}.json"
          expect(response).to be_successful
          expect(PublishedPage.exists?(slug: published_page.slug)).to eq(false)

          expect(
            UserHistory.exists?(
              acting_user_id: admin.id,
              action: UserHistory.actions[:page_unpublished],
              topic_id: topic_id,
            ),
          ).to be(true)
        end
      end
    end
  end

  context "when disabled" do
    before { SiteSetting.enable_page_publishing = false }

    it "returns 404 for any article" do
      get published_page.path
      expect(response.status).to eq(404)
    end
  end
end
