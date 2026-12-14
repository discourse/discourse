# frozen_string_literal: true

describe DiscourseSolved::TopicAnswerMixin do
  let(:topic) { Fabricate(:topic) }
  let(:post) { Fabricate(:post, topic: topic) }
  let(:guardian) { Guardian.new }

  before { Fabricate(:solved_topic, topic: topic, answer_post: post) }

  it "sets has_accepted_answer in each serializer" do
    [
      TopicListItemSerializer,
      SearchTopicListItemSerializer,
      SuggestedTopicSerializer,
      UserSummarySerializer::TopicSerializer,
    ].each do |serializer|
      json = serializer.new(topic, scope: guardian, root: false).as_json
      expect(json[:has_accepted_answer]).to be_truthy
    end
  end
end

describe DiscourseSolved::TopicAnswerMixin, "#can_have_answer" do
  fab!(:category) do
    Fabricate(:category).tap do |c|
      c.custom_fields[DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD] = "true"
      c.save!
    end
  end
  fab!(:topic) { Fabricate(:topic, category:) }

  let(:json) { TopicListItemSerializer.new(topic, scope: Guardian.new, root: false).as_json }

  it "is sent as false when the category does not show an empty box on unsolved topics" do
    expect(json).to include(can_have_answer: false)
  end

  it "is true when the category shows an empty box on unsolved topics" do
    category.custom_fields[DiscourseSolved::EMPTY_BOX_ON_UNSOLVED_CUSTOM_FIELD] = "true"
    category.save!

    expect(json).to include(can_have_answer: true)
  end
end
