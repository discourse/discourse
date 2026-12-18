# frozen_string_literal: true

describe DiscourseAi::Translation::TopicCandidates do
  before do
    SiteSetting.ai_translation_backfill_start_date = 1.day.ago.utc.to_date.iso8601
    SiteSetting.ai_translation_category_scope = "all"
    SiteSetting.ai_translation_categories = ""
  end

  describe ".get" do
    it "does not return bot topics" do
      topic = Fabricate(:topic, user: Discourse.system_user)

      expect(DiscourseAi::Translation::TopicCandidates.get).not_to include(topic)
    end

    describe "SiteSetting.ai_translation_include_bot_content" do
      it "includes bot topics when enabled" do
        SiteSetting.ai_translation_include_bot_content = true
        bot_topic = Fabricate(:topic, user: Discourse.system_user)
        regular_topic = Fabricate(:topic)

        topics = DiscourseAi::Translation::TopicCandidates.get
        expect(topics).to include(bot_topic)
        expect(topics).to include(regular_topic)
      end
    end

    it "returns topics created on or after the backfill start date" do
      SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      start_date = DiscourseAi::Translation.backfill_start_at
      older_topic = Fabricate(:topic, created_at: start_date - 1.second)
      topic_at_start_date = Fabricate(:topic, created_at: start_date)
      newer_topic = Fabricate(:topic, created_at: start_date + 1.second)

      topics = described_class.get
      expect(topics).not_to include(older_topic)
      expect(topics).to include(topic_at_start_date, newer_topic)
    end

    it "returns banner topics even when older than the backfill start date" do
      start_date = 30.days.ago
      SiteSetting.ai_translation_backfill_start_date = start_date.utc.to_date.iso8601
      banner_topic =
        Fabricate(:topic, archetype: Archetype.banner, created_at: start_date - 30.days)

      expect(DiscourseAi::Translation::TopicCandidates.get).to include(banner_topic)
    end

    it "returns banner topics even when no regular categories are included" do
      SiteSetting.ai_translation_category_scope = "include"
      SiteSetting.ai_translation_categories = ""
      SiteSetting.ai_translation_personal_messages = "none"

      banner_topic = Fabricate(:topic, archetype: Archetype.banner)

      expect(DiscourseAi::Translation::TopicCandidates.get).to include(banner_topic)
    end

    it "does not return deleted banner topics" do
      banner_topic = Fabricate(:topic, archetype: Archetype.banner, deleted_at: Time.now)

      expect(DiscourseAi::Translation::TopicCandidates.get).not_to include(banner_topic)
    end

    it "does not return deleted topics" do
      topic = Fabricate(:topic, deleted_at: Time.now)

      expect(DiscourseAi::Translation::TopicCandidates.get).not_to include(topic)
    end

    describe "category and PM filtering" do
      fab!(:target_category, :category)
      fab!(:non_target_category, :category)
      fab!(:group)
      fab!(:pm, :private_message_topic)
      fab!(:group_pm) { Fabricate(:private_message_topic, allowed_groups: [group]) }
      fab!(:target_topic) { Fabricate(:topic, category: target_category) }
      fab!(:non_target_topic) { Fabricate(:topic, category: non_target_category) }

      it "includes topics from private categories by default" do
        private_category = Fabricate(:private_category, group:)
        private_topic = Fabricate(:topic, category: private_category)

        expect(DiscourseAi::Translation::TopicCandidates.get).to include(private_topic)
      end

      it "includes only topics from public categories when configured" do
        private_category = Fabricate(:private_category, group:)
        private_topic = Fabricate(:topic, category: private_category)
        SiteSetting.ai_translation_category_scope = "public"

        topics = DiscourseAi::Translation::TopicCandidates.get
        expect(topics).to include(target_topic)
        expect(topics).not_to include(private_topic)
      end

      it "includes topics from selected categories and subcategories" do
        subcategory = Fabricate(:category, parent_category: target_category)
        subcategory_topic = Fabricate(:topic, category: subcategory)
        SiteSetting.ai_translation_category_scope = "include"
        SiteSetting.ai_translation_categories = target_category.id.to_s

        topics = DiscourseAi::Translation::TopicCandidates.get
        expect(topics).to include(target_topic, subcategory_topic)
        expect(topics).not_to include(non_target_topic)
      end

      it "returns no regular topics when no categories are included" do
        SiteSetting.ai_translation_category_scope = "include"
        SiteSetting.ai_translation_categories = ""
        SiteSetting.ai_translation_personal_messages = "none"

        topics = DiscourseAi::Translation::TopicCandidates.get
        expect(topics).not_to include(target_topic)
        expect(topics).not_to include(non_target_topic)
        expect(topics).not_to include(pm)
        expect(topics).not_to include(group_pm)
      end

      it "excludes all PMs when pm_translation_scope is none" do
        SiteSetting.ai_translation_category_scope = "exclude"
        SiteSetting.ai_translation_categories = non_target_category.id.to_s
        SiteSetting.ai_translation_personal_messages = "none"

        topics = DiscourseAi::Translation::TopicCandidates.get
        expect(topics).to include(target_topic)
        expect(topics).not_to include(pm)
        expect(topics).not_to include(group_pm)
      end

      it "includes group PMs but not personal PMs when pm_translation_scope is group" do
        SiteSetting.ai_translation_category_scope = "exclude"
        SiteSetting.ai_translation_categories = non_target_category.id.to_s
        SiteSetting.ai_translation_personal_messages = "group"

        topics = DiscourseAi::Translation::TopicCandidates.get
        expect(topics).to include(target_topic)
        expect(topics).not_to include(pm)
        expect(topics).to include(group_pm)
      end

      it "includes all PMs when pm_translation_scope is all" do
        SiteSetting.ai_translation_category_scope = "exclude"
        SiteSetting.ai_translation_categories = non_target_category.id.to_s
        SiteSetting.ai_translation_personal_messages = "all"

        topics = DiscourseAi::Translation::TopicCandidates.get
        expect(topics).to include(target_topic)
        expect(topics).to include(pm)
        expect(topics).to include(group_pm)
      end
    end
  end

  describe ".needs_localization" do
    fab!(:target_category, :category)

    before do
      SiteSetting.ai_translation_backfill_start_date = 100.days.ago.utc.to_date.iso8601
      SiteSetting.content_localization_supported_locales = "en|ja|de"
      SiteSetting.ai_translation_category_scope = "all"
      SiteSetting.ai_translation_categories = ""
      SiteSetting.ai_translation_personal_messages = "none"
    end

    it "returns [topic_id, target_locale] pairs for topics needing localization" do
      topic = Fabricate(:topic, locale: "es", category: target_category)

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).to include([topic.id, "en"])
      expect(pairs).to include([topic.id, "ja"])
      expect(pairs).to include([topic.id, "de"])
    end

    it "excludes topics without a detected locale" do
      Fabricate(:topic, locale: nil, category: target_category)

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).to be_empty
    end

    it "excludes fully translated topics" do
      topic = Fabricate(:topic, locale: "es", category: target_category)
      Fabricate(:topic_localization, topic: topic, locale: "en")
      Fabricate(:topic_localization, topic: topic, locale: "ja")
      Fabricate(:topic_localization, topic: topic, locale: "de")

      pairs = described_class.needs_localization(limit: 10)
      topic_ids = pairs.map(&:first)
      expect(topic_ids).not_to include(topic.id)
    end

    it "returns only missing locale pairs for partially translated topics" do
      topic = Fabricate(:topic, locale: "es", category: target_category)
      Fabricate(:topic_localization, topic: topic, locale: "en")

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).not_to include([topic.id, "en"])
      expect(pairs).to include([topic.id, "ja"])
      expect(pairs).to include([topic.id, "de"])
    end

    it "handles base-locale deduplication (ja_JP localization covers ja target)" do
      topic = Fabricate(:topic, locale: "es", category: target_category)
      Fabricate(:topic_localization, topic: topic, locale: "en")
      Fabricate(:topic_localization, topic: topic, locale: "ja_JP")
      Fabricate(:topic_localization, topic: topic, locale: "de_DE")

      pairs = described_class.needs_localization(limit: 10)
      topic_ids = pairs.map(&:first)
      expect(topic_ids).not_to include(topic.id)
    end

    it "respects the limit parameter" do
      3.times { Fabricate(:topic, locale: "es", category: target_category) }

      pairs = described_class.needs_localization(limit: 2)
      expect(pairs.size).to eq(2)
    end

    it "returns empty when no locales are configured" do
      SiteSetting.content_localization_supported_locales = ""

      pairs = described_class.needs_localization(limit: 10)
      expect(pairs).to be_empty
    end
  end

  describe ".calculate_completion_per_locale" do
    before do
      SiteSetting.ai_translation_category_scope = "all"
      SiteSetting.ai_translation_categories = ""
    end

    context "when (scenario A) 'done' determined by topic's locale" do
      it "returns total = done if all topics are in the locale" do
        locale = "pt_BR"
        Fabricate(:topic, locale:)
        Topic.update_all(locale: locale)
        Fabricate(:topic, locale: "pt")

        completion =
          DiscourseAi::Translation::TopicCandidates.calculate_completion_per_locale(locale)
        expect(completion).to eq({ done: 2, total: 2 })
      end

      it "returns correct done and total if some topics are in the locale" do
        locale = "es"
        Fabricate(:topic, locale:)
        Fabricate(:topic, locale: "not_es")

        completion =
          DiscourseAi::Translation::TopicCandidates.calculate_completion_per_locale(locale)
        expect(completion).to eq({ done: 1, total: 2 })
      end
    end

    context "when (scenario B) 'done' determined by topic localizations" do
      it "returns done = total if all topics have a localization in the locale" do
        locale = "pt_BR"
        Fabricate(:topic, locale: "en")
        Topic.all.each do |topic|
          topic.update(locale: "en")
          Fabricate(:topic_localization, topic:, locale:)
        end
        TopicLocalization.order("RANDOM()").first.update(locale: "pt")

        completion =
          DiscourseAi::Translation::TopicCandidates.calculate_completion_per_locale(locale)
        expect(completion).to eq({ done: Topic.count, total: Topic.count })
      end

      it "returns correct done and total if some topics have a localization in the locale" do
        locale = "es"
        topic1 = Fabricate(:topic, locale: "en")
        topic2 = Fabricate(:topic, locale: "fr")
        Fabricate(:topic_localization, topic: topic1, locale:)
        Fabricate(:topic_localization, topic: topic2, locale: "not_es")

        completion =
          DiscourseAi::Translation::TopicCandidates.calculate_completion_per_locale(locale)
        topics_with_locale = Topic.where.not(locale: nil).count
        expect(completion).to eq({ done: 1, total: topics_with_locale })
      end
    end

    it "returns the correct done and total based on (scenario A & B) `topic.locale` and `TopicLocalization` in the specified locale" do
      locale = "es"

      # translated candidates
      Fabricate(:topic, locale:)
      topic2 = Fabricate(:topic, locale: "en")
      Fabricate(:topic_localization, topic: topic2, locale:)

      # untranslated candidate
      topic4 = Fabricate(:topic, locale: "fr")
      Fabricate(:topic_localization, topic: topic4, locale: "zh_CN")

      # not a candidate as it is a bot topic
      topic3 = Fabricate(:topic, user: Discourse.system_user, locale: "de")
      Fabricate(:topic_localization, topic: topic3, locale:)

      completion = DiscourseAi::Translation::TopicCandidates.calculate_completion_per_locale(locale)
      translated_candidates = 2 # topic1 + topic2
      total_candidates = Topic.count - 1 # excluding the bot topic
      expect(completion).to eq({ done: translated_candidates, total: total_candidates })
    end

    it "does not allow done to exceed total when topic.locale and topic_localization both exist" do
      locale = "es"
      topic = Fabricate(:topic, locale:)
      Fabricate(:topic_localization, topic:, locale:)

      completion = DiscourseAi::Translation::TopicCandidates.calculate_completion_per_locale(locale)
      expect(completion).to eq({ done: 1, total: 1 })
    end

    it "returns nil - nil for done and total when no topics are present" do
      SiteSetting.ai_translation_backfill_start_date = ""

      completion = DiscourseAi::Translation::TopicCandidates.calculate_completion_per_locale("es")
      expect(completion).to eq({ done: 0, total: 0 })
    end
  end

  describe ".progress_summary" do
    fab!(:target_category, :category)

    before do
      SiteSetting.content_localization_supported_locales = "en_GB|fr"
      SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      SiteSetting.ai_translation_category_scope = "include_strict"
      SiteSetting.ai_translation_categories = target_category.id.to_s
      SiteSetting.ai_translation_personal_messages = "none"
    end

    it "counts eligible, fully translated, and undetected topics" do
      fully_translated_topic = Fabricate(:topic, category: target_category, locale: "en_US")
      Fabricate(:topic_localization, topic: fully_translated_topic, locale: "fr")
      Fabricate(:topic, category: target_category, locale: "en_US")
      Fabricate(:topic, category: target_category, locale: nil)

      expect(described_class.progress_summary).to eq(
        {
          target_type: "topic",
          total_count: 3,
          translated_count: 1,
          needs_language_detection_count: 1,
        },
      )
    end

    it "handles non-supported source locales and variant localizations" do
      fully_translated_de = Fabricate(:topic, category: target_category, locale: "de")
      Fabricate(:topic_localization, topic: fully_translated_de, locale: "en_US")
      Fabricate(:topic_localization, topic: fully_translated_de, locale: "fr_FR")

      partial_de = Fabricate(:topic, category: target_category, locale: "de")
      Fabricate(:topic_localization, topic: partial_de, locale: "fr_FR")
      Fabricate(:topic_localization, topic: partial_de, locale: "fr_CA")

      expect(described_class.progress_summary).to eq(
        {
          target_type: "topic",
          total_count: 2,
          translated_count: 1,
          needs_language_detection_count: 0,
        },
      )
    end
  end

  describe ".progress_details" do
    fab!(:target_category, :category)

    before do
      SiteSetting.content_localization_supported_locales = "en_GB|fr"
      SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
      SiteSetting.ai_translation_category_scope = "include_strict"
      SiteSetting.ai_translation_categories = target_category.id.to_s
      SiteSetting.ai_translation_personal_messages = "none"
    end

    it "returns translated, pending, and eligible counts per configured locale" do
      translated_topic = Fabricate(:topic, category: target_category, locale: "EN-US")
      Fabricate(:topic_localization, topic: translated_topic, locale: "FR-fr")
      Fabricate(:topic, category: target_category, locale: "en-US")
      Fabricate(:topic, category: target_category, locale: nil)

      expect(described_class.progress_details).to eq(
        {
          target_type: "topic",
          locales: [
            { locale: "en_GB", translated_count: 0, pending_count: 1, eligible_count: 1 },
            { locale: "fr", translated_count: 1, pending_count: 2, eligible_count: 3 },
          ],
        },
      )
    end
  end
end
