# frozen_string_literal: true

describe DiscourseSolved::TopicAnswerMixin do
  fab!(:topic)
  fab!(:post_1) { Fabricate(:post, topic:) }
  fab!(:post_2) { Fabricate(:post, topic:) }

  it "returns true for has_accepted_answer when topic has an answer" do
    Fabricate(:solved_topic, topic:, answer_post: post_2)

    json = TopicListItemSerializer.new(topic, scope: Guardian.new, root: false).as_json
    expect(json).to include(has_accepted_answer: true)
  end

  it "returns false for has_accepted_answer when topic has no answer" do
    json = TopicListItemSerializer.new(topic, scope: Guardian.new, root: false).as_json
    expect(json).to include(has_accepted_answer: false)
  end
end

describe DiscourseSolved::TopicAnswerMixin, "#can_have_answer" do
  fab!(:category) do
    Fabricate(:category).tap do |cat|
      cat.enable_accepted_answers = true
      cat.save!
    end
  end
  fab!(:topic) { Fabricate(:topic, category:) }

  it "is false when the category does not show an empty box on unsolved topics" do
    json = TopicListItemSerializer.new(topic, scope: Guardian.new, root: false).as_json

    expect(json).to include(can_have_answer: false)
  end

  it "is true when the category shows an empty box on unsolved topics" do
    category.empty_box_on_unsolved = true
    category.save!

    json = TopicListItemSerializer.new(topic, scope: Guardian.new, root: false).as_json

    expect(json).to include(can_have_answer: true)
  end

  context "when serialized in a topic list" do
    fab!(:empty_box_category) do
      Fabricate(:category).tap do |cat|
        cat.enable_accepted_answers = true
        cat.empty_box_on_unsolved = true
        cat.save!
      end
    end
    fab!(:empty_box_topic) { Fabricate(:topic, category: empty_box_category) }
    fab!(:private_message, :private_message_topic)

    def can_have_answer_by_topic_id(topics)
      topic_list = TopicList.new("latest", nil, Topic.where(id: topics.map(&:id)))

      TopicListSerializer.new(topic_list, scope: Guardian.new).as_json[:topic_list][
        :topics
      ].to_h { |serialized_topic| [serialized_topic[:id], serialized_topic[:can_have_answer]] }
    end

    it "matches the per-category value" do
      expect(can_have_answer_by_topic_id([topic, empty_box_topic, private_message])).to eq(
        topic.id => false,
        empty_box_topic.id => true,
        private_message.id => false,
      )
    end

    it "runs zero discourse_solved_category_settings queries once the cache is warm" do
      other_topics = Array.new(3) { Fabricate(:topic, category: Fabricate(:category)) }

      can_have_answer_by_topic_id([topic])

      warm_queries =
        track_sql_queries do
          expect(can_have_answer_by_topic_id([topic, empty_box_topic, *other_topics])).to include(
            topic.id => false,
            empty_box_topic.id => true,
          )
        end

      expect(
        warm_queries.count { |query| query.include?("discourse_solved_category_settings") },
      ).to eq(0)
    end
  end
end
