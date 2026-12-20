# frozen_string_literal: true

RSpec.describe Admin::PermalinksController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: permalinks.search.json
      it "filters url" do
        Fabricate(:permalink, url: "/forum/23", topic_id: 1)
        Fabricate(:permalink, url: "/forum/98", topic_id: 1)
        Fabricate(:permalink, url: "/discuss/topic/45", topic_id: 1)
        Fabricate(:permalink, url: "/discuss/topic/76", topic_id: 1)

        get "/admin/permalinks.json", params: { filter: "topic" }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result.length).to eq(2)
      end

      it "filters external url" do
        Fabricate(:permalink, external_url: "http://google.com")
        Fabricate(:permalink, external_url: "http://wikipedia.org")
        Fabricate(:permalink, external_url: "http://www.discourse.org")
        Fabricate(:permalink, external_url: "http://try.discourse.org")

        get "/admin/permalinks.json", params: { filter: "discourse" }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result.length).to eq(2)
      end

      it "filters url and external url both" do
        Fabricate(:permalink, url: "/forum/23", external_url: "http://google.com")
        Fabricate(:permalink, url: "/discourse/98", external_url: "http://wikipedia.org")
        Fabricate(:permalink, url: "/discuss/topic/45", external_url: "http://discourse.org")
        Fabricate(:permalink, url: "/discuss/topic/76", external_url: "http://try.discourse.org")

        get "/admin/permalinks.json", params: { filter: "discourse" }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result.length).to eq(3)
      end
    end

    shared_examples "permalinks inaccessible" do
      # parity: permalinks.access.admin-only
      it "denies access with a 404 response" do
        get "/admin/permalinks.json", params: { filter: "topic" }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "permalinks inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "permalinks inaccessible"
    end
  end

  describe "#create" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: permalinks.create.targets
      it "works for topics" do
        topic = Fabricate(:topic)

        post "/admin/permalinks.json",
             params: {
               permalink: {
                 url: "/topics/771",
                 permalink_type: "topic",
                 permalink_type_value: topic.id,
               },
             }

        expect(response.status).to eq(200)
        expect(Permalink.last).to have_attributes(
          url: "topics/771",
          topic_id: topic.id,
          post_id: nil,
          category_id: nil,
          tag_id: nil,
          external_url: nil,
          user_id: nil,
        )
      end

      it "works for posts" do
        some_post = Fabricate(:post)

        post "/admin/permalinks.json",
             params: {
               permalink: {
                 url: "/topics/771/8291",
                 permalink_type: "post",
                 permalink_type_value: some_post.id,
               },
             }

        expect(response.status).to eq(200)
        expect(Permalink.last).to have_attributes(
          url: "topics/771/8291",
          topic_id: nil,
          post_id: some_post.id,
          category_id: nil,
          tag_id: nil,
          external_url: nil,
          user_id: nil,
        )
      end

      it "works for categories" do
        category = Fabricate(:category)

        post "/admin/permalinks.json",
             params: {
               permalink: {
                 url: "/forums/11",
                 permalink_type: "category",
                 permalink_type_value: category.id,
               },
             }

        expect(response.status).to eq(200)
        expect(Permalink.last).to have_attributes(
          url: "forums/11",
          topic_id: nil,
          post_id: nil,
          category_id: category.id,
          tag_id: nil,
          external_url: nil,
          user_id: nil,
        )
      end

      it "works for tags" do
        tag = Fabricate(:tag)

        post "/admin/permalinks.json",
             params: {
               permalink: {
                 url: "/forums/12",
                 permalink_type: "tag",
                 permalink_type_value: tag.name,
               },
             }

        expect(response.status).to eq(200)
        expect(Permalink.last).to have_attributes(
          url: "forums/12",
          topic_id: nil,
          post_id: nil,
          category_id: nil,
          tag_id: tag.id,
          external_url: nil,
          user_id: nil,
        )
      end

      it "works for users" do
        user = Fabricate(:user)

        post "/admin/permalinks.json",
             params: {
               permalink: {
                 url: "/people/42",
                 permalink_type: "user",
                 permalink_type_value: user.id,
               },
             }

        expect(response.status).to eq(200)
        expect(Permalink.last).to have_attributes(
          url: "people/42",
          topic_id: nil,
          post_id: nil,
          category_id: nil,
          tag_id: nil,
          external_url: nil,
          user_id: user.id,
        )
      end

      # parity: permalinks.create.invalid
      it "returns the validation errors when the URL is taken" do
        topic = Fabricate(:topic)
        Fabricate(:permalink, url: "/topics/771", topic_id: topic.id)

        expect do
          post "/admin/permalinks.json",
               params: {
                 permalink: {
                   url: "/topics/771",
                   permalink_type: "topic",
                   permalink_type_value: topic.id,
                 },
               }
        end.not_to change { Permalink.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq(["Url has already been taken"])
      end
    end

    shared_examples "permalink creation not allowed" do
      it "prevents creation with a 404 response" do
        topic = Fabricate(:topic)

        expect do
          post "/admin/permalinks.json",
               params: {
                 permalink: {
                   url: "/topics/771",
                   permalink_type: "topic",
                   permalink_type_value: topic.id,
                 },
               }
        end.not_to change { Permalink.count }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "permalink creation not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "permalink creation not allowed"
    end
  end

  describe "#show, #update and #destroy" do
    fab!(:topic)
    fab!(:permalink) { Fabricate(:permalink, url: "/old/1", topic_id: topic.id) }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: permalinks.show
      it "returns one permalink" do
        get "/admin/permalinks/#{permalink.id}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["permalink"]).to include(
          "url" => "old/1",
          "topic_id" => topic.id,
        )
      end

      # parity: permalinks.edit.retarget
      it "retargets a permalink to an external URL" do
        put "/admin/permalinks/#{permalink.id}.json",
            params: {
              permalink: {
                url: "/old/1",
                permalink_type: "external_url",
                permalink_type_value: "https://example.com/new",
              },
            }

        expect(response.status).to eq(200)
        expect(permalink.reload).to have_attributes(
          topic_id: nil,
          external_url: "https://example.com/new",
        )
      end

      # parity: permalinks.edit.invalid
      it "returns the validation errors when the URL is taken" do
        Fabricate(:permalink, url: "/old/2", topic_id: topic.id)

        put "/admin/permalinks/#{permalink.id}.json",
            params: {
              permalink: {
                url: "/old/2",
                permalink_type: "topic",
                permalink_type_value: topic.id,
              },
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to be_present
        expect(permalink.reload.url).to eq("old/1")
      end

      # parity: permalinks.delete
      it "deletes a permalink" do
        delete "/admin/permalinks/#{permalink.id}.json"

        expect(response.status).to eq(200)
        expect(Permalink.exists?(permalink.id)).to eq(false)
      end

      # parity: permalinks.show.missing
      it "returns 404 for an unknown permalink" do
        get "/admin/permalinks/0.json"

        expect(response.status).to eq(404)
      end
    end

    # parity: permalinks.access.admin-only
    it "returns 404 for a moderator and a user on every action" do
      [moderator, user].each do |who|
        sign_in(who)

        get "/admin/permalinks/#{permalink.id}.json"
        expect(response.status).to eq(404)
        put "/admin/permalinks/#{permalink.id}.json",
            params: {
              permalink: {
                url: "/x",
                permalink_type: "topic",
                permalink_type_value: topic.id,
              },
            }
        expect(response.status).to eq(404)
        delete "/admin/permalinks/#{permalink.id}.json"
        expect(response.status).to eq(404)
      end

      expect(permalink.reload.url).to eq("old/1")
    end
  end
end
