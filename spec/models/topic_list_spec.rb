# frozen_string_literal: true

RSpec.describe TopicList do
  let!(:topic) do
    t = Fabricate(:topic)
    t.allowed_user_ids = [t.user.id]
    t
  end

  let(:user) { topic.user }
  let(:topic_list) { TopicList.new("liked", user, [topic]) }

  before { TopicList.preloaded_custom_fields.clear }

  after { TopicList.preloaded_custom_fields.clear }

  describe ".preloaded_custom_fields" do
    it "returns unique values" do
      TopicList.preloaded_custom_fields << "test"
      TopicList.preloaded_custom_fields << "test"
      TopicList.preloaded_custom_fields << "apple"

      expect(TopicList.preloaded_custom_fields).to eq(Set.new(%w[test apple]))
    end
  end

  describe "preload" do
    it "allows preloading of data" do
      preloaded_topic = false
      preloader =
        lambda do |topics, topic_list|
          expect(TopicList === topic_list).to eq(true)
          expect(topics.length).to eq(1)
          preloaded_topic = true
        end

      TopicList.on_preload(&preloader)

      topic_list.topics
      expect(preloaded_topic).to eq(true)

      TopicList.cancel_preload(&preloader)
    end
  end

  describe "#load_topics" do
    it "loads additional data for serialization" do
      category_user =
        CategoryUser.create!(
          user: user,
          category: topic.category,
          notification_level: NotificationLevels.all[:regular],
        )

      topic = topic_list.load_topics.first

      expect(topic.category_user_data).to eq(category_user)
    end

    it "preloads first_post association" do
      first_post = Fabricate(:post, topic: topic, post_number: 1)
      topic.update!(first_post: first_post)

      loaded_topic = topic_list.load_topics.first

      expect(loaded_topic.association(:first_post).loaded?).to eq(true)
      expect(loaded_topic.first_post).to eq(first_post)
    end

    context "with preloaded category custom fields" do
      before { Site.preloaded_category_custom_fields << "test_field" }
      after { Site.reset_preloaded_category_custom_fields }

      it "preloads them on the topics' categories" do
        categories = Fabricate.times(3, :category)
        categories.first.upsert_custom_fields("test_field" => "test_value")
        categories.each { |category| Fabricate(:topic, category:) }
        topics = Topic.where(category: categories).order(:id).to_a
        topics.each { |t| t.allowed_user_ids = [] }

        loaded = TopicList.new("latest", user, topics).load_topics

        queries =
          track_sql_queries do
            expect(loaded.map { |t| t.category.custom_fields["test_field"] }).to eq(
              ["test_value", nil, nil],
            )
          end
        expect(queries).to be_empty
      end
    end
  end

  describe "#top_tags" do
    it "returns the topic tags" do
      tag = Fabricate(:tag, topics: [topic])
      other_tag = Fabricate(:tag, topics: [topic], name: "use-anywhere")
      expect(topic_list.top_tags).to eq(
        [
          { id: tag.id, name: tag.name, slug: tag.slug, count: 1 },
          { id: other_tag.id, name: other_tag.name, slug: other_tag.slug, count: 1 },
        ],
      )
    end

    describe "when there are tags restricted to a category" do
      fab!(:category)
      fab!(:topic) { Fabricate(:topic, category: category) }
      fab!(:other_topic, :topic) # uncategorized
      fab!(:tag) { Fabricate(:tag, topics: [topic], categories: [category], name: "category-tag") }
      fab!(:other_tag) { Fabricate(:tag, topics: [topic], name: "use-anywhere") }
      let(:topic_list) do
        TopicList.new(
          "latest",
          topic.user,
          [topic],
          category: category.id,
          category_id: category.id,
        )
      end

      it "returns tags used in the category" do
        expect(topic_list.top_tags).to eq(
          [
            { id: tag.id, name: tag.name, slug: tag.slug, count: 1 },
            { id: other_tag.id, name: other_tag.name, slug: other_tag.slug, count: 1 },
          ],
        )
      end

      it "with no category, should return all tags" do
        expect(TopicList.new("latest", other_topic.user, [other_topic]).top_tags).to eq(
          [
            { id: tag.id, name: tag.name, slug: tag.slug, count: 1 },
            { id: other_tag.id, name: other_tag.name, slug: other_tag.slug, count: 1 },
          ],
        )
      end

      it "with another category with no tags, should return no tags" do
        other_category = Fabricate(:category)
        topic3 = Fabricate(:topic, category: other_category)
        list =
          TopicList.new(
            "latest",
            topic3.user,
            [topic3],
            category: other_category.id,
            category_id: other_category.id,
          )
        expect(list.top_tags).to be_empty
      end
    end
  end

  describe "#preload_key" do
    let(:category) { Fabricate(:category) }
    let(:tag) { Fabricate(:tag) }

    it "returns topic_list" do
      topic_list = TopicList.new("latest", nil, nil, category: category, category_id: category.id)
      expect(topic_list.preload_key).to eq("topic_list")
    end
  end
end
