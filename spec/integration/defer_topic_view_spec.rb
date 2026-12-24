# frozen_string_literal: true

RSpec.describe "TopicsController.defer_topic_view" do
  fab!(:topic)
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

  before { Jobs.run_immediately! }

  it "does nothing if topic does not exist" do
    topic.destroy!
    expect {
      Scheduler::Defer.capture_later do
        TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
      end
    }.not_to change { TopicViewItem.count }
  end

  it "does nothing if user from ID does not exist" do
    user.destroy!
    expect {
      Scheduler::Defer.capture_later do
        TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
      end
    }.not_to change { TopicViewItem.count }
  end

  it "does nothing if the topic is a shared draft" do
    topic.shared_draft = Fabricate(:shared_draft)

    expect {
      Scheduler::Defer.capture_later do
        TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
      end
    }.not_to change { TopicViewItem.count }
  end

  it "does nothing if user cannot see topic" do
    topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

    expect {
      Scheduler::Defer.capture_later do
        TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
      end
    }.not_to change { TopicViewItem.count }
  end

  it "creates a topic view" do
    expect {
      Scheduler::Defer.capture_later do
        TopicsController.defer_topic_view(topic.id, "1.2.3.4", user.id)
      end
    }.to change { TopicViewItem.count }
  end
end
