# frozen_string_literal: true

require_relative "../../script/bulk_import/discourse_merger/artifacts"
require_relative "../../script/bulk_import/discourse_merger/redirect_rules"

RSpec.describe PermalinksController do
  fab!(:topic)
  fab!(:first_post) { Fabricate(:post, topic:) }
  fab!(:reply) { Fabricate(:post, topic:) }

  before do
    SiteSetting.permalink_normalizations =
      BulkImport::DiscourseMerge::RedirectRules.entries("incoming").join("|")
  end

  describe "#show" do
    it "routes namespaced source links to their mapped destination records" do
      user = Fabricate(:user, username: "renamed_user")
      tag = Fabricate(:tag, name: "renamed-tag")
      category = Fabricate(:category)
      examples = [
        ["t/42", { topic: }, %w[t/42 t/stale/42?u=alex]],
        ["t/42/3", { post: reply }, %w[t/42/3 t/stale/42/3?u=alex]],
        ["c/12", { category: }, %w[c/old-parent/old-child/12]],
        ["c/27", { tag: }, %w[c/retired-category/27]],
        ["tag/14", { tag: }, %w[tag/14 tag/stale/14]],
        ["u/alex", { user: }, %w[u/alex users/alex]],
      ]
      examples.each do |key, target, paths|
        permalink = Fabricate(:permalink, url: "incoming/#{key}", **target)
        paths.each do |path|
          source = "/incoming/#{path}"
          expect(Permalink.find_by_url(source)).to eq(permalink)
          get source
          expect(response.status).to eq(301)
          expect(response).to redirect_to(target.values.first.relative_url)
        end
      end

      get topic.relative_url
      expect(response.status).to eq(200)
    end

    it "redirects renamed public groups, badges, and published pages to destination paths" do
      group = Fabricate(:group)
      badge = Fabricate(:badge)
      page = Fabricate(:published_page, topic:, public: true)
      [
        ["g/veras-team", "groups/veras-team/", "/g/#{group.name}"],
        ["badges/5", "badges/5/old-award", "/badges/#{badge.id}/#{badge.slug}"],
        ["pub/old-page", "pub/old-page/", page.path],
      ].each do |key, source, destination|
        Fabricate(:permalink, url: "incoming/#{key}", external_url: destination)
        get "/incoming/#{source}"
        expect(response.status).to eq(301)
        expect(response).to redirect_to(destination)
      end
    end

    it "resolves the native last-post target again after a new reply arrives" do
      # The exported last_topics entry points at this route for the mapped topic ID.
      target = "/t/#{topic.id}/last"
      get target, headers: { "Accept" => "application/json" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["current_post_number"]).to eq(reply.post_number)

      new_reply = Fabricate(:post, topic:)
      get target, headers: { "Accept" => "application/json" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["current_post_number"]).to eq(new_reply.post_number)
    end

    it "resolves restricted reply and share links only for readers with access" do
      group = Fabricate(:group)
      category = Fabricate(:private_category, group:)
      private_topic = Fabricate(:topic, category:)
      Fabricate(:post, topic: private_topic)
      private_reply = Fabricate(:post, topic: private_topic)
      Fabricate(:permalink, url: "incoming/t/42/3", post: private_reply)

      paths = %w[/incoming/t/stale/42/3?u=alex /incoming/t/42/3]
      paths.each do |path|
        get path
        expect(response.status).to eq(404)
        expect(response.headers["Location"]).to be_nil
      end

      sign_in(Fabricate(:user, groups: [group]))
      paths.each do |path|
        get path
        expect(response.status).to eq(301)
        expect(response).to redirect_to(private_reply.relative_url)
      end
    end
  end
end
