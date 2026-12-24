# frozen_string_literal: true

RSpec.describe Jobs::ProtectEventZoomLinks do
  fab!(:host, :admin)
  fab!(:form, :event_registration_form)

  let(:invite) { "https://us06web.zoom.us/j/123456789?pwd=private-passcode&from=calendar" }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.livestream_zoom_enabled = true
  end

  it "protects existing posts, translations and revisions without changing the join link on a rerun" do
    post = create_post_with_event(host, %(status="public" livestream="true" location="#{invite}"))
    post.revise(host, { raw: post.raw + "\nUpdated." }, force_new_version: true)

    # Reproduce a post published before invites were stored separately.
    raw = post.raw.sub("[event ", %([event registrationFormId="#{form.id}" ))
    post.update_columns(raw:, cooked: post.cook(raw, topic_id: post.topic_id))
    post.event.update_columns(
      registration_form_id: form.id,
      registration_form: form.definition,
      description: "Join #{invite}",
    )
    translation =
      post.localizations.create!(
        locale: "fr",
        localizer_user_id: host.id,
        post_version: post.version,
        raw: post.raw,
        cooked: post.cooked,
      )
    expect(post.cooked).to include("private-passcode")

    2.times { described_class.new.execute_onceoff({}) }

    post.reload
    translation.reload
    expect(post.raw).to include("/t/-/#{post.topic_id}/zoom")
    expect(post.event.location).to end_with("/t/-/#{post.topic_id}/zoom")
    expect(post.event.description).to eq("Join #{post.event.location}")
    expect(post.event.livestream_url).to eq(invite)
    [
      post.raw,
      post.cooked,
      translation.raw,
      translation.cooked,
      post.post_revisions.sole.modifications.to_json,
    ].each do |content|
      expect(content).not_to include("123456789")
      expect(content).not_to include("private-passcode")
    end
  end
end
