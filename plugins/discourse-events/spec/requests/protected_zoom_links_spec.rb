# frozen_string_literal: true

RSpec.describe "Protected Zoom links" do
  fab!(:host, :admin)
  fab!(:member, :user)
  fab!(:form, :event_registration_form)

  let(:meeting_number) { "123456789" }
  let(:passcode) { "private-passcode" }
  let(:zoom_url) { "https://us06web.zoom.us/j/#{meeting_number}?pwd=#{passcode}" }
  let(:event_post) do
    create_post_with_event(
      host,
      %(status="public" livestream="true" location="#{zoom_url}" registrationFormId="#{form.id}"),
    )
  end
  let(:event_path) { "/discourse-post-event/events/#{event_post.id}" }
  let(:signature_path) { "/discourse-calendar/livestream/zoom/signature.json" }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.livestream_zoom_enabled = true
    SiteSetting.livestream_zoom_sdk_key = "sdk-key"
    SiteSetting.livestream_zoom_sdk_secret = "sdk-secret"
  end

  def expect_no_credentials(content)
    expect(content).not_to include(meeting_number)
    expect(content).not_to include(passcode)
  end

  def register_for_event
    registration = {
      key: SecureRandom.uuid,
      revision: event_post.event.registration_revision,
      answers: {
        team: "Design",
      },
    }
    post "#{event_path}/invitees.json",
         params: {
           invitee: {
             status: "going",
             registration: registration.to_json,
           },
         }
    expect(response).to have_http_status(:ok)
  end

  it "keeps credentials out of the post, public topic and event" do
    topic_id = event_post.topic_id
    expect(event_post.raw).to include("/t/-/#{topic_id}/zoom")
    expect_no_credentials(event_post.raw)
    expect_no_credentials(event_post.cooked)
    event_post.rebake!
    expect_no_credentials(event_post.reload.cooked)

    [
      "/raw/#{topic_id}/1",
      "/t/#{topic_id}.json",
      event_post.topic.relative_url,
      "#{event_path}.json",
    ].each do |path|
      get path
      expect(response).to have_http_status(:ok)
      expect_no_credentials(response.body)
    end
  end

  it "does not resolve another topic's private link when its public URL is copied" do
    copy =
      create_post_with_event(
        host,
        %(status="public" livestream="true" location="#{event_post.event.location}"),
      )
    expect(copy.event.livestream_url).not_to eq(zoom_url)
    get "/discourse-post-event/events/#{copy.id}.json"
    expect(response).to have_http_status(:ok)
    expect_no_credentials(response.body)
  end

  it "forgets the invite when the host removes the meeting" do
    raw = event_post.raw.sub(event_post.event.location, "https://youtube.com/live/abc")
    event_post.revise(host, { raw: })

    expect(event_post.reload.event_zoom_link).to be_nil
    expect(event_post.event.livestream_url).to eq("https://youtube.com/live/abc")
  end

  it "redacts copies of the meeting link in the notes while preserving unrelated meetings" do
    other = "https://zoom.us/j/987654321"
    raw = "#{event_post.raw}\n[Join](#{zoom_url}) or [another meeting](#{other})"
    event_post.revise(host, { raw: }, force_new_version: true)

    expect(event_post.reload.raw).to include("[Join](#{event_post.event.location})", other)
    expect_no_credentials(event_post.raw)
    expect_no_credentials(event_post.cooked)
    expect_no_credentials(event_post.post_revisions.sole.modifications.to_json)
  end

  it "only gives registered attendees the external invitation when the Zoom SDK is disabled" do
    SiteSetting.livestream_zoom_enabled = false
    expect_no_credentials(event_post.raw)
    get "#{event_path}.json"
    expect(response).to have_http_status(:ok)
    expect_no_credentials(response.body)
    expect(response.parsed_body.fetch("event")).not_to have_key("livestream_onebox")

    sign_in(member)
    get "#{event_path}.json"
    expect(response.parsed_body.dig("event", "zoom_registration_required")).to be(true)
    expect_no_credentials(response.body)

    register_for_event
    get "#{event_path}.json"
    expect(response).to have_http_status(:ok)
    event = response.parsed_body.fetch("event")
    expect(event).to include(
      "is_zoom_livestream" => false,
      "zoom_registration_required" => false,
      "livestream_url" => zoom_url,
    )
    expect(event).not_to have_key("livestream_onebox")

    delete "#{event_path}/invitees/#{event_post.event.invitees.sole.id}.json"
    expect(response).to have_http_status(:ok)
    get "#{event_path}.json"
    expect(response.parsed_body.dig("event", "zoom_registration_required")).to be(true)
    expect_no_credentials(response.body)
  end

  it "releases the link and Zoom join payload only while the attendee is registered" do
    sign_in(member)
    get "#{event_path}.json"
    expect(response.parsed_body.dig("event", "zoom_registration_required")).to be(true)
    expect_no_credentials(response.body)
    get signature_path, params: { topic_id: event_post.topic_id }
    expect(response).to have_http_status(:forbidden)

    register_for_event
    get "#{event_path}.json"
    expect(response.parsed_body.dig("event", "livestream_url")).to eq(zoom_url)
    get signature_path, params: { topic_id: event_post.topic_id }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include(
      "meeting_number" => meeting_number,
      "password" => passcode,
    )

    delete "#{event_path}/invitees/#{event_post.event.invitees.sole.id}.json"
    expect(response).to have_http_status(:ok)
    get "#{event_path}.json"
    expect(response).to have_http_status(:ok)
    expect_no_credentials(response.body)
    get signature_path, params: { topic_id: event_post.topic_id }
    expect(response).to have_http_status(:forbidden)
  end

  it "preserves and replaces a private URL without exposing either passcode in the edit history" do
    sign_in(host)
    post =
      create_post_with_event(
        host,
        %(status="public" livestream="true" url="#{zoom_url}" registrationFormId="#{form.id}"),
      )
    get "/discourse-post-event/events/#{post.id}.json"
    expect(response).to have_http_status(:ok)
    expect_no_credentials(response.body)

    post.revise(host, { raw: post.raw + "\nUpdated notes." }, force_new_version: true)
    expect(post.reload.event.livestream_url).to eq(zoom_url)
    expect(post.post_revisions).to be_present
    replacement = zoom_url.sub(passcode, "new-passcode")
    post.revise(host, { raw: post.raw.sub(post.event.url, replacement) })
    expect(post.reload.event.livestream_url).to eq(replacement)
    [post.raw, post.cooked, post.post_revisions.pluck(:modifications).to_json].each do |content|
      expect_no_credentials(content)
      expect(content).not_to include("new-passcode")
    end
  end

  it "leaves account-only livestreams public until a host adds a required form" do
    post =
      create_post_with_event(
        host,
        %(status="public" livestream="true" location="#{zoom_url}" registrationForm="account"),
      )
    expect(post.raw).to include(zoom_url)
    expect(post.event.livestream_url).to eq(zoom_url)

    post.revise(host, { raw: post.raw + "\nSee you soon." }, force_new_version: true)
    raw = post.raw.sub('registrationForm="account"', %(registrationFormId="#{form.id}"))
    post.revise(host, { raw: }, force_new_version: true)
    expect(post.reload.event.livestream_url).to eq(zoom_url)
    expect_no_credentials(post.raw)
    expect_no_credentials(post.cooked)
    expect(post.post_revisions.count).to eq(2)
    expect_no_credentials(post.post_revisions.pluck(:modifications).to_json)
  end

  it "restores the original invitation when the host removes the required form" do
    SiteSetting.livestream_zoom_enabled = false
    event_post

    raw = event_post.raw.sub(%( registrationFormId="#{form.id}"), "")
    event_post.revise(host, { raw: }, force_new_version: true)

    event_post.reload
    expect(event_post.event_zoom_link).to be_nil
    expect(event_post.raw).to include(zoom_url)
    expect(event_post.raw).not_to include("/t/-/#{event_post.topic_id}/zoom")
    expect(event_post.cooked).to include(zoom_url)
    expect(event_post.event.location).to eq(zoom_url)
    expect(event_post.event.livestream_url).to eq(zoom_url)

    get "#{event_path}.json"
    expect(response).to have_http_status(:ok)
    event = response.parsed_body.fetch("event")
    expect(event).to include(
      "is_zoom_livestream" => false,
      "location" => zoom_url,
      "livestream_url" => zoom_url,
    )
    expect(event).not_to have_key("zoom_registration_required")
  end
end
