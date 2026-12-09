# frozen_string_literal: true

describe Jobs::ProcessLocalizedCooked do
  subject(:job) { described_class.new }

  fab!(:post)
  fab!(:post_localization) do
    Fabricate(
      :post_localization,
      post: post,
      locale: "ja",
      raw: "これはテスト投稿です。",
      cooked: "<p>これはテスト投稿です。</p>",
    )
  end

  it "returns when the post_localization cannot be found" do
    expect { job.execute(post_localization_id: 999_999) }.not_to raise_error
  end

  it "returns when the post_localization's post is deleted" do
    post_localization.post.destroy!
    expect { job.execute(post_localization_id: post_localization.id) }.not_to raise_error
  end

  it "returns when the post_localization's topic is deleted" do
    post_localization.post.topic.destroy!
    expect { job.execute(post_localization_id: post_localization.id) }.not_to raise_error
  end

  it "does not replace cooked when LocalizedCookedPostProcessor returns blank" do
    LocalizedCookedPostProcessor.any_instance.expects(:html).returns(" ")
    original_cooked = post_localization.cooked

    job.execute(post_localization_id: post_localization.id)

    post_localization.reload
    expect(post_localization.cooked).to eq(original_cooked)
  end

  it "updates cooked when processor makes changes" do
    processed_html = "<p>これはテスト投稿です。</p><div class='onebox'>Processed</div>"
    LocalizedCookedPostProcessor.any_instance.expects(:html).returns(processed_html)

    job.execute(post_localization_id: post_localization.id)

    post_localization.reload
    expect(post_localization.cooked).to eq(processed_html)
  end

  it "does not update cooked when processor returns same content" do
    LocalizedCookedPostProcessor.any_instance.expects(:html).returns(post_localization.cooked)

    expect { job.execute(post_localization_id: post_localization.id) }.not_to change {
      post_localization.reload.cooked
    }
  end

  it "publishes MessageBus notification" do
    processed_html = "<p>これはテスト投稿です。</p><div class='onebox'>Processed</div>"
    LocalizedCookedPostProcessor.any_instance.expects(:html).returns(processed_html)

    messages =
      MessageBus.track_publish("/topic/#{post.topic_id}") do
        job.execute(post_localization_id: post_localization.id)
      end

    expect(messages.length).to eq(1)
    expect(messages.first.data[:type]).to eq(:localized)
    expect(messages.first.data[:id]).to eq(post.id)
  end

  it "restricts private message notifications to the topic audience" do
    recipient = Fabricate(:user)
    private_message_post = Fabricate(:private_message_post, recipient: recipient)
    private_message_localization =
      Fabricate(
        :post_localization,
        post: private_message_post,
        locale: "ja",
        raw: "これはテスト投稿です。",
        cooked: "<p>これはテスト投稿です。</p>",
      )

    messages =
      MessageBus.track_publish("/topic/#{private_message_post.topic_id}") do
        job.execute(post_localization_id: private_message_localization.id)
      end

    expect(messages.length).to eq(1)
    message = messages.first
    expect(message.data).to eq(type: :localized, id: private_message_post.id)
    expect(message.user_ids).to contain_exactly(
      *private_message_post.topic.secure_audience_publish_messages[:user_ids],
    )
  end

  it "processes oneboxes and images" do
    stub_image_size
    onebox_html = <<~HTML
      <aside class="onebox">
        <article class="onebox-body">
          <h3><a href="https://www.discourse.org">Discourse</a></h3>
          <p>A platform for community discussion</p>
        </article>
      </aside>
    HTML

    post_localization.update!(
      raw: "Check out https://www.discourse.org",
      cooked: "<p>Check out https://www.discourse.org</p>\n#{onebox_html}",
    )

    job.execute(post_localization_id: post_localization.id)

    post_localization.reload
    expect(post_localization.cooked).to include("onebox")
  end

  describe "recook" do
    it "re-cooks the localization from its raw before processing when recook is true" do
      post_localization.update!(raw: "新しい本文です。", cooked: "<p>古いHTML</p>")

      job.execute(post_localization_id: post_localization.id, recook: true)

      post_localization.reload
      expect(post_localization.cooked).to include("新しい本文です。")
      expect(post_localization.cooked).not_to include("古いHTML")
    end

    it "keeps a cached onebox resolving to media as a link when the localizer can't embed media" do
      url = "https://image.com/picture"
      onebox = Onebox::Engine::ImageOnebox.new(url).to_html
      Oneboxer.stubs(:cached_onebox).with(url).returns(onebox)
      Oneboxer.stubs(:onebox).with(url, anything).returns(onebox)
      SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
      post_localization.update_columns(raw: url, localizer_user_id: post.user_id)
      stub_image_size

      job.execute(post_localization_id: post_localization.id, recook: true)

      expect(Nokogiri::HTML5.fragment(post_localization.reload.cooked).css("img")).to be_empty
    end

    it "uses the stored cooked when recook is not set" do
      post_localization.update!(raw: "新しい本文です。", cooked: "<p>古いHTML</p>")

      job.execute(post_localization_id: post_localization.id)

      expect(post_localization.reload.cooked).to include("古いHTML")
    end
  end

  describe "topic localization excerpt" do
    fab!(:topic)
    fab!(:first_post) { Fabricate(:post, topic: topic, post_number: 1) }
    fab!(:first_post_localization) do
      Fabricate(
        :post_localization,
        post: first_post,
        locale: "ja",
        raw: "これは最初の投稿です。",
        cooked: "<p>これは最初の投稿です。</p>",
      )
    end
    fab!(:topic_localization) do
      Fabricate(:topic_localization, topic: topic, locale: "ja", title: "日本語タイトル")
    end

    it "updates topic localization excerpt when processing first post" do
      job.execute(post_localization_id: first_post_localization.id)

      topic_localization.reload
      expect(topic_localization.excerpt).to eq("これは最初の投稿です。")
    end

    it "leaves the excerpt empty while the first post is hidden" do
      first_post.hide!(PostActionType.types[:off_topic])

      job.execute(post_localization_id: first_post_localization.id)

      expect(topic_localization.reload.excerpt).to be_nil
    end

    it "does not update excerpt when processing non-first post" do
      second_post = Fabricate(:post, topic: topic, post_number: 2)
      second_post_localization =
        Fabricate(
          :post_localization,
          post: second_post,
          locale: "ja",
          raw: "これは2番目の投稿です。",
          cooked: "<p>これは2番目の投稿です。</p>",
        )

      job.execute(post_localization_id: second_post_localization.id)

      topic_localization.reload
      expect(topic_localization.excerpt).to be_nil
    end

    it "does not error when topic localization does not exist" do
      topic_localization.destroy!

      expect { job.execute(post_localization_id: first_post_localization.id) }.not_to raise_error
    end
  end
end
