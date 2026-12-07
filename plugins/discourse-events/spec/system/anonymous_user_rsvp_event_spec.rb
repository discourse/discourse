# frozen_string_literal: true

describe "Anonymous user RSVPing to an event" do
  fab!(:admin)
  fab!(:user) { Fabricate(:user, username: "testuser", password: "supersecurepassword") }
  fab!(:topic) { Fabricate(:topic, user: admin) }

  let(:post_event_page) { PageObjects::Pages::DiscourseEvents::PostEvent.new }
  let(:login_page) { PageObjects::Pages::Login.new }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:staff]
    EmailToken.confirm(Fabricate(:email_token, user:).token)
    PostCreator.create!(
      admin,
      topic_id: topic.id,
      raw: "[event start='2222-02-22 14:22' status='public']\n[/event]",
    )
  end

  it "automatically saves the RSVP after login" do
    visit(topic.url)

    expect(post_event_page).to have_going_button

    post_event_page.going

    expect(login_page).to be_open

    login_page.fill(username: user.username, password: "supersecurepassword").click_login

    expect(page).to have_current_path(%r{/t/#{topic.slug}/#{topic.id}})
    expect(post_event_page).to have_going_status
  end

  it "honors the selected meeting when its time changes during login" do
    event = DiscourseEvents::Events::Event.find(topic.first_post.id)
    event.update!(recurrence: "every_week")
    start = event.starts_at + 1.week

    visit(topic.url)
    find(".event-occurrences__date:nth-child(2)").click
    post_event_page.going
    expect(login_page).to be_open

    event.update!(original_starts_at: event.original_starts_at + 1.hour)
    login_page.fill(username: user.username, password: "supersecurepassword").click_login
    expect(page).to have_current_path(%r{/t/#{topic.slug}/#{topic.id}})

    response =
      DiscourseEvents::Events::OccurrenceResponse
        .joins(:invitee)
        .where(invitee: { post_id: event.id, user_id: user.id })
        .sole
    expect(response.starts_at).to eq_time(start + 1.hour)
    expect(response.status).to eq(DiscourseEvents::Events::Invitee.statuses[:going])
  end

  it "does not apply a deferred series RSVP to a replacement event" do
    post = topic.first_post
    event = DiscourseEvents::Events::Event.find(post.id)
    event.update!(recurrence: "every_week")
    visit(topic.url)
    post_event_page.going_all_following
    expect(login_page).to be_open

    start = event.starts_at
    event.destroy!
    replacement = Fabricate(:event, post:, original_starts_at: start, recurrence: "every_week")
    invitee =
      Fabricate(
        :invitee,
        event: replacement,
        user:,
        status: DiscourseEvents::Events::Invitee.statuses[:interested],
      )
    login_page.fill(username: user.username, password: "supersecurepassword").click_login
    expect(page).to have_current_path(%r{/t/#{topic.slug}/#{topic.id}})

    expect(invitee.reload).not_to be_recurring
    expect(invitee.status).to eq(DiscourseEvents::Events::Invitee.statuses[:interested])
  end

  it "overwrites an existing RSVP when an anon clicks a different status and logs in" do
    event = DiscourseEvents::Events::Event.find(topic.first_post.id)
    DiscourseEvents::Events::Invitee.create_attendance!(user.id, event.id, :not_going)

    visit(topic.url)
    post_event_page.going

    expect(login_page).to be_open
    login_page.fill(username: user.username, password: "supersecurepassword").click_login

    expect(page).to have_current_path(%r{/t/#{topic.slug}/#{topic.id}})
    expect(post_event_page).to have_going_status

    invitee = DiscourseEvents::Events::Invitee.find_by(user_id: user.id, post_id: event.id)
    expect(invitee.status).to eq(DiscourseEvents::Events::Invitee.statuses[:going])
  end

  context "when the site is invite-only without login required" do
    before do
      SiteSetting.invite_only = true
      SiteSetting.login_required = false
    end

    it "does not show RSVP buttons to anonymous users" do
      visit(topic.url)
      expect(post_event_page).to have_no_going_menu
      expect(page).to have_no_css(".going-button")
    end
  end
end
