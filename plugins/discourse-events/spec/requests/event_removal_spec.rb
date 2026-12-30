# frozen_string_literal: true

RSpec.describe "Removing an event through a post edit" do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:leader) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:attendee) { Fabricate(:user, refresh_auto_groups: true) }

  before do
    Jobs.run_immediately!
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    leader.update!(trust_level: TrustLevel[4])
    Group.refresh_automatic_groups!
  end

  it "refuses the removal to an editor who is not allowed to manage the event" do
    post = create_post_with_event(admin)
    invitee = DiscourseEvents::Events::Invitee.create_attendance!(attendee.id, post.id, :going)

    sign_in(leader)

    put "/posts/#{post.id}.json", params: { post: { raw: "The event is cancelled." } }

    expect(response.status).to eq(422)
    expect(post.reload.event).to be_present
    expect(DiscourseEvents::Events::Invitee.exists?(id: invitee.id)).to eq(true)
  end
end
