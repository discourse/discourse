# frozen_string_literal: true

RSpec.describe "noindex on raw post text" do
  fab!(:topic)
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
