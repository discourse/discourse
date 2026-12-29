# frozen_string_literal: true

describe AssignMailer do
  fab!(:assignee, :user)
  fab!(:topic)

  before { SiteSetting.assign_enabled = true }

  it "lets the assignee unsubscribe" do
    message = described_class.send_assignment(assignee, topic, topic.user).message
    key = UnsubscribeKey.find_by!(user: assignee, unsubscribe_key_type: "assignment").key
    url = "#{Discourse.base_url}/email/unsubscribe/#{key}"

    expect(message.to).to contain_exactly(assignee.email)
    expect(message.header["List-Unsubscribe"].to_s).to eq("<#{url}>")
    expect(message.body.to_s).to include(url)
  end
end
