# frozen_string_literal: true

RSpec.describe DiscoursePolicy::PolicyMailer do
  fab!(:post)
  fab!(:user) { Fabricate(:user, last_seen_at: 1.minute.ago) }

  before do
    enable_current_plugin
    Jobs.run_immediately!
  end

  it "emails people who have read the policy" do
    PostTiming.create!(topic: post.topic, post_number: post.post_number, user:, msecs: 100)

    described_class.send_email(user, post)

    expect(ActionMailer::Base.deliveries.sole.to).to contain_exactly(user.email)
  end
end
