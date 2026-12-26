# frozen_string_literal: true

describe DiscourseAi::Translation::TopicLocalizer do
  before { enable_current_plugin }

  describe ".localize" do
    fab!(:topic) do
      Fabricate(
        :topic,
        title: "this is a cat topic :)",
        excerpt: "cats are great. how many do you have?",
      )
    end
    let(:translator) { mock }
    let(:translated_title) { "これは猫の話題です :)" }
    let(:fancy_title) { "これは猫の話題です :slight_smile:" }
    let(:target_locale) { "ja" }

    def topic_title_translator_stub(opts)
      mock = instance_double(DiscourseAi::Translation::TopicTitleTranslator)
      allow(DiscourseAi::Translation::TopicTitleTranslator).to receive(:new).with(
        text: opts[:text],
        target_locale: opts[:target_locale],
        topic: opts[:topic] || topic,
        llm_model: be_nil,
      ).and_return(mock)
      allow(mock).to receive(:translate).and_return(opts[:translated])
    end

    it "returns nil if topic is blank" do
      expect(described_class.localize(nil, "ja")).to eq(nil)
    end

    it "returns nil if target_locale is blank" do
      expect(described_class.localize(topic, nil)).to eq(nil)
      expect(described_class.localize(topic, "")).to eq(nil)
    end

    it "returns nil if target_locale is same as topic locale" do
      topic.locale = "en"

      expect(described_class.localize(topic, "en")).to eq(nil)
    end

    it "returns nil if target_locale shares the topic's base language" do
      topic.locale = "zh_CN"

      expect(described_class.localize(topic, "zh_TW")).to eq(nil)
    end

    it "translates with topic and locale" do
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )

      described_class.localize(topic, "ja")
    end

    it "normalizes dashes to underscores and symbol type for locale" do
      topic_title_translator_stub(
        { text: topic.title, target_locale: "zh_CN", translated: "这是一个猫主题 :)" },
      )

      described_class.localize(topic, "zh-CN")
    end

    it "finds or creates a TopicLocalization and sets its fields" do
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )

      expect {
        res = described_class.localize(topic, target_locale)
        expect(res).to be_a(TopicLocalization)
        expect(res).to have_attributes(
          topic_id: topic.id,
          locale: target_locale,
          title: translated_title,
          excerpt: nil,
          fancy_title: fancy_title,
          localizer_user_id: Discourse.system_user.id,
        )
      }.to change { TopicLocalization.count }.by(1)
    end

    it "updates an existing TopicLocalization and leaves its excerpt untouched" do
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )

      localization =
        Fabricate(
          :topic_localization,
          topic:,
          locale: "ja",
          title: "old title",
          excerpt: "old excerpt",
          fancy_title: "old_fancy_title",
        )
      expect {
        expect(described_class.localize(topic, "ja")).to have_attributes(
          id: localization.id,
          title: translated_title,
          fancy_title: fancy_title,
          excerpt: "old excerpt",
        )
        expect(localization.reload).to have_attributes(
          title: translated_title,
          fancy_title: fancy_title,
          excerpt: "old excerpt",
        )
      }.to_not change { TopicLocalization.count }
    end

    it "derives the excerpt from an existing first post localization on create" do
      first_post = Fabricate(:post, topic: topic, post_number: 1)
      Fabricate(:post_localization, post: first_post, locale: "ja", cooked: "<p>最初の投稿です。</p>")
      topic.reload
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )

      localization = described_class.localize(topic, "ja")

      expect(localization.excerpt).to eq("最初の投稿です。")
    end

    it "does not derive an excerpt from a hidden first post" do
      first_post = Fabricate(:post, topic: topic, post_number: 1)
      first_post.update_column(:hidden, true)
      Fabricate(:post_localization, post: first_post, locale: "ja", cooked: "<p>最初の投稿です。</p>")
      topic.reload
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )

      localization = described_class.localize(topic, "ja")

      expect(localization.excerpt).to be_nil
    end

    it "does not derive an excerpt from a first post localized to another locale" do
      first_post = Fabricate(:post, topic: topic, post_number: 1)
      Fabricate(
        :post_localization,
        post: first_post,
        locale: "es",
        cooked: "<p>Es el primer post.</p>",
      )
      topic.reload
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )

      localization = described_class.localize(topic, "ja")

      expect(localization.excerpt).to be_nil
    end

    it "repairs a missing excerpt on an existing localization without a new translation" do
      first_post = Fabricate(:post, topic: topic, post_number: 1)
      Fabricate(:post_localization, post: first_post, locale: "ja", cooked: "<p>最初の投稿です。</p>")
      topic.reload
      localization =
        Fabricate(:topic_localization, topic:, locale: "ja", title: "古いタイトル", excerpt: nil)
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )

      expect { described_class.localize(topic, "ja") }.to change { localization.reload.excerpt }

      expect(localization.reload).to have_attributes(title: translated_title, excerpt: "最初の投稿です。")
    end

    it "does not translate the excerpt with the post translator" do
      expect(topic.excerpt).to be_present
      topic_title_translator_stub(
        { text: topic.title, target_locale: "ja", translated: translated_title },
      )
      allow(DiscourseAi::Translation::PostRawTranslator).to receive(:new)

      described_class.localize(topic, "ja")

      expect(DiscourseAi::Translation::PostRawTranslator).not_to have_received(:new)
    end
  end
end
