# frozen_string_literal: true

RSpec.describe MessageBusRecipientOptions do
  def audience_of(**recipients)
    MessageBus.track_publish("/test") { MessageBus.publish("/test", 1, recipients) }.first.audience
  end

  it "includes the clients that match any of the users or groups" do
    audience = audience_of(user_ids: [1], group_ids: [2])

    expect(audience.include?(user: 1, group: [])).to eq(true)
    expect(audience.include?(user: 3, group: [2])).to eq(true)
    expect(audience.include?(user: 3, group: [4])).to eq(false)
  end

  it "requires the client to match client_ids as well" do
    audience = audience_of(user_ids: [1], client_ids: ["abc"])

    expect(audience.include?(user: 1, client: "abc")).to eq(true)
    expect(audience.include?(user: 1, client: "def")).to eq(false)
    expect(audience.include?(user: 2, client: "abc")).to eq(false)
  end

  it "includes everyone when the only recipients are nil" do
    expect(audience_of(group_ids: nil)).to eq(MessageBus.audience(:everyone))
  end

  it "rejects a message without recipients" do
    expect { MessageBus.publish("/test", 1) }.to raise_error(ArgumentError, /:to/)
  end
end
