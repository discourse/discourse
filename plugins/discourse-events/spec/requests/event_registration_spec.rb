# frozen_string_literal: true

RSpec.describe "Event registration" do
  fab!(:host, :user)
  fab!(:member, :user)
  fab!(:event) { Fabricate(:event, user: host) }
  let(:definition) do
    {
      "title" => "Workshop registration",
      "description" => "Help us prepare.",
      "fields" => [
        {
          "id" => "track",
          "label" => "Track",
          "type" => "radio",
          "required" => true,
          "choices" => [{ "id" => "design", "label" => "Design" }],
        },
        { "id" => "consent", "label" => "I agree", "type" => "checkbox", "required" => true },
        {
          "id" => "days",
          "label" => "Days",
          "type" => "checkboxes",
          "required" => false,
          "choices" => [
            { "id" => "fri", "label" => "Friday" },
            { "id" => "sat", "label" => "Saturday" },
          ],
        },
      ],
    }
  end
  let(:answers) { { "track" => "design", "consent" => true, "days" => %w[sat fri] } }
  let(:payload) do
    { key: SecureRandom.uuid, revision: event.reload.registration_revision, answers: }
  end
  let(:url) { "/discourse-post-event/events/#{event.id}/invitees.json" }

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    event.update!(registration_form: definition)
    sign_in(member)
  end

  it "returns the existing RSVP when a member retries Going without a form" do
    event.update!(registration_form: nil, max_attendees: 2)
    post url, params: { invitee: { status: "going" } }
    expect(response).to have_http_status(:ok)
    invitee = event.invitees.sole
    [2, 1].each do |capacity|
      event.update!(max_attendees: capacity)
      post url, params: { invitee: { status: "going" } }
      expect(response).to have_http_status(:ok)
      expect(event.invitees.reload.sole).to eq(invitee)
    end
  end

  it "keeps a silent submission exportable after the host enables notifications and removes the form" do
    definition["fields"].first["label"] = "withdrawn_at"
    event.update!(registration_form: definition, registration_notify: false)
    post url, params: { invitee: { status: "going", registration: payload.to_json } }
    expect(response).to have_http_status(:ok)
    event.update!(registration_notify: true, registration_form: nil)
    Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
    expect(event.reload.registration_topic_id).to be_nil
    expect(event.registrations.sole.report_skipped).to be(true)

    sign_in(host)
    get "/discourse-post-event/events/#{event.id}.json"
    expect(response.parsed_body.dig("event", "can_export_registrations")).to be(true)
    report = DiscourseEvents::Events::RegistrationExport.new(event, host)
    row = report.header.zip(report.each_row.first).to_h
    expect(row).to include("withdrawn_at" => nil, "withdrawn_at (2)" => "Design")
  end

  it "snapshots the library form and returns only the questions to the member" do
    Jobs.run_immediately!
    admin = Fabricate(:admin)
    form = DiscourseEvents::Events::RegistrationForm.create!(definition:)
    post =
      create_post_with_event(
        admin,
        %(status="public" registrationFormId="#{form.id}"),
        2.days.from_now,
      )
    expect(post.event).to have_attributes(
      registration_form_id: form.id,
      registration_form: definition,
    )
    form.update!(definition: definition.merge("title" => "Revised workshop"))
    post.revise(admin, { raw: post.raw + "\nNew room." })
    expect(post.reload.event.registration_form).to eq(definition)
    later_post =
      create_post_with_event(
        admin,
        %(status="public" registrationFormId="#{form.id}"),
        3.days.from_now,
      )
    expect(later_post.event.registration_form.fetch("title")).to eq("Revised workshop")
    freeze_time 5.days.from_now
    form.trash!(admin)
    post.revise(admin, { raw: post.raw + "\nRoom confirmed." })
    expect(post.reload.event.registration_form).to eq(definition)
    get "/discourse-post-event/events/#{post.id}.json"
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["event"].fetch("registration_form")).to eq(
      definition.slice("fields"),
    )
    expect(response.parsed_body["event"]["registration_revision"]).to be_present
    expect(response.parsed_body["event"]["can_export_registrations"]).to be(false)
  end

  it "reads the host's notification choice from the post and shows it only to hosts" do
    admin = Fabricate(:admin)
    form = DiscourseEvents::Events::RegistrationForm.create!(definition:)
    event_post =
      create_post_with_event(
        admin,
        %(status="public" registrationFormId="#{form.id}" registrationNotify="false"),
        2.days.from_now,
      )
    expect(event_post.event.registration_notify).to be(false)

    sign_in(admin)
    get "/discourse-post-event/events/#{event_post.event.id}.json"
    expect(response.parsed_body.dig("event", "registration_notify")).to be(false)
    sign_in(member)
    get "/discourse-post-event/events/#{event_post.event.id}.json"
    expect(response.parsed_body["event"]).not_to have_key("registration_notify")

    other_admin = Fabricate(:admin)
    notify_on = event_post.raw.sub(' registrationNotify="false"', "")
    expect(event_post.revise(other_admin, { raw: notify_on })).to be(false)
    expect(event_post.errors.full_messages).to include(
      I18n.t("discourse_post_event.errors.models.event.registration_hosts"),
    )
    expect(event_post.event.reload.registration_notify).to be(false)

    event_post.reload.revise(admin, { raw: notify_on })
    expect(event_post.event.reload.registration_notify).to be(true)
  end

  it "requires a host to remove an event with submissions through either editing or deletion" do
    Jobs.run_immediately!
    owner = Fabricate(:admin)
    editor = Fabricate(:admin)
    event_post = create_post_with_event(owner, 'status="public"', 2.days.from_now)
    tracked_event = event_post.event
    submission = Fabricate(:event_registration, event: tracked_event)
    replacement = "The event has been cancelled."

    sign_in(editor)
    expect(event_post.revise(editor, { raw: replacement })).to be(false)
    delete "/discourse-post-event/events/#{tracked_event.id}.json"
    expect(response).to have_http_status(:forbidden)
    expect(tracked_event.registrations.reload).to contain_exactly(submission)

    expect(event_post.reload.revise(owner, { raw: replacement })).to be(true)
    expect(DiscourseEvents::Events::Event.exists?(tracked_event.id)).to be(false)
  end

  it "leaves tracking off by default and reports account-only registrations to the host PM" do
    Jobs.run_immediately!
    admin = Fabricate(:admin)
    event_post = create_post_with_event(admin, 'status="public"', 2.days.from_now)
    tracked_event = event_post.event
    attend_url = "/discourse-post-event/events/#{tracked_event.id}/invitees.json"
    post attend_url, params: { invitee: { status: "going" } }
    expect(response).to have_http_status(:ok)
    expect(tracked_event.registrations).to be_empty
    expect(tracked_event.reload.registration_topic_id).to be_nil

    original_raw = event_post.raw
    event_post.revise(
      admin,
      { raw: original_raw.sub('status="public"', 'status="public" registrationForm="account"') },
    )
    expect(tracked_event.reload.registration_form).to include(
      "builtin" => "account",
      "fields" => [],
    )
    get "/discourse-post-event/events/#{tracked_event.id}.json"
    serialized = response.parsed_body.fetch("event")
    expect(serialized.fetch("registration_form")).to eq("builtin" => "account", "fields" => [])
    revision = serialized.fetch("registration_revision")
    registrants = Fabricate.times(2, :user)
    registrants.each do |registrant|
      sign_in(registrant)
      registration = { key: SecureRandom.uuid, revision:, answers: { email: "unused@example.com" } }
      post attend_url, params: { invitee: { status: "going", registration: registration.to_json } }
      expect(response).to have_http_status(:ok)
    end
    submissions = tracked_event.registrations.order(:id)
    expect(submissions.pluck(:username, :email, :answers)).to eq(
      registrants.map { |u| [u.username, u.email, {}] },
    )
    reports =
      Topic
        .find(tracked_event.reload.registration_topic_id)
        .posts
        .where("post_number > 1")
        .order(:post_number)
    expect(reports.pluck(:id)).to eq(submissions.pluck(:report_post_id))
    registrants
      .zip(reports)
      .each do |registrant, report|
        expect(report.raw).to include(registrant.username)
        expect(report.raw).not_to include(registrant.email)
      end
    csv = DiscourseEvents::Events::RegistrationExport.new(tracked_event, admin)
    expect(csv.each_row.to_a.map(&:second)).to eq(registrants.map(&:email))

    event_post.revise(admin, { raw: original_raw })
    expect(tracked_event.reload.registration_form).to be_nil
    expect(tracked_event.registrations.count).to eq(2)
  end

  it "rejects unknown, embedded, or conflicting registration form references" do
    admin = Fabricate(:admin)
    sign_in(admin)
    encoded = ERB::Util.url_encode(definition.to_json)
    form = DiscourseEvents::Events::RegistrationForm.create!(definition:)
    removed = DiscourseEvents::Events::RegistrationForm.create!(definition:)
    removed.trash!(admin)
    [
      %(registrationFormId="99999999"),
      %(registrationFormId="#{removed.id}"),
      %(registrationForm="#{encoded}"),
      %(registrationFormId="#{form.id}" registrationForm="account"),
    ].each do |attribute|
      post "/posts.json",
           params: {
             title: "Workshop registration test",
             raw:
               %([event start="#{2.days.from_now.iso8601}" status="public" #{attribute}]\n[/event]),
           }
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.fetch("errors").join).to include(
        I18n.t("discourse_post_event.errors.models.event.unknown_registration_form"),
      )
    end
  end

  it "authorizes the CSV export for the creator and listed hosts" do
    cohost = Fabricate(:user)
    event.update!(host_user_ids: [cohost.id])
    params = { entity: "event_registrations", args: { id: event.id } }
    post("/export_csv/export_entity.json", params:)
    expect(response).to have_http_status(:unprocessable_entity)
    expect(Jobs::PrepareEventRegistrationExport.jobs).to be_empty
    [host, cohost].each do |recipient|
      sign_in(recipient)
      post("/export_csv/export_entity.json", params:)
      expect(response).to have_http_status(:ok)
      expect(Jobs::PrepareEventRegistrationExport.jobs.last.fetch("args").first).to include(
        "event_id" => event.id.to_s,
        "user_id" => recipient.id,
      )
    end
    post "/export_csv/export_entity.json", params: { entity: "event_registrations" }
    expect(response).to have_http_status(:unprocessable_entity)

    SiteSetting.discourse_events_enabled = false
    expect { post("/export_csv/export_entity.json", params:) }.not_to change {
      Jobs::PrepareEventRegistrationExport.jobs.size
    }
    expect(response).to have_http_status(:unprocessable_entity)
    expect { DiscourseEvents::Events::RegistrationExport.new(event, host) }.to raise_error(
      Discourse::InvalidAccess,
    )
  end

  it "accepts an explicit empty response to an optional form" do
    field = { "id" => "notes", "type" => "text", "label" => "Notes", "required" => false }
    event.update!(registration_form: definition.merge("fields" => [field]))
    post url,
         params: {
           invitee: {
             status: "going",
             registration: payload.merge(answers: {}).to_json,
           },
         }
    expect(response).to have_http_status(:ok)
    expect(event.registrations.sole.answers).to eq({})
  end

  it "keeps a committed RSVP and recovers the host PM when the queue is unavailable" do
    Jobs::ReportEventRegistrations.stubs(:client_push).raises(Redis::CannotConnectError)
    post url, params: { invitee: { status: "going", registration: payload.to_json } }
    expect(response).to have_http_status(:ok)
    expect(event.invitees.sole).to be_going
    submission = event.registrations.sole
    expect(submission.report_post_id).to be_nil
    Jobs::ReportEventRegistrations.unstub(:client_push)

    recovery = Jobs::RetryEventRegistrationReports.new
    recovery.execute({})
    expect(Jobs::ReportEventRegistrations.jobs).to be_empty
    freeze_time 15.minutes.from_now
    recovery.execute({})
    expect(Jobs::ReportEventRegistrations.jobs.sole.fetch("args").first.fetch("event_id")).to eq(
      event.id,
    )
    Jobs::ReportEventRegistrations.drain
    expect(submission.reload.report_post_id).to be_present
    expect(event.registrations.unreported).to be_empty
    recovery.execute({})
    expect(Jobs::ReportEventRegistrations.jobs).to be_empty
    Jobs::ReportEventRegistrations.new.execute(event_id: event.id)
    expect(Topic.find(event.reload.registration_topic_id).posts.count).to eq(2)
  end

  it "requires a question in custom event forms and leaves display text out of reports" do
    text = { "id" => "welcome", "type" => "display_text", "content" => "Meet at the entrance." }
    expect(event.update(registration_form: definition.merge("fields" => [text]))).to be(false)
    expect(event.errors[:registration_form]).to include(
      I18n.t("discourse_post_event.errors.models.event.registration_form_needs_field"),
    )
    question = { "id" => "arrival", "type" => "text", "label" => "Arrival", "required" => false }
    event.update!(registration_form: definition.merge("fields" => [text, question]))
    post url,
         params: {
           invitee: {
             status: "going",
             registration: payload.merge(answers: { welcome: "unused" }).to_json,
           },
         }
    expect(response).to have_http_status(:ok)
    registration = event.registrations.sole
    expect(registration.answers).to eq({})
    expect(event.invitees.sole).to be_going
    expect(registration.report_body).not_to include(text.fetch("content"), "unused")
    report = DiscourseEvents::Events::RegistrationExport.new(event, host)
    expect(report.header).to eq(
      %w[username submitted_at occurrence_starts_at recurring withdrawn_at Arrival],
    )
    expect(report.each_row.to_a.sole.size).to eq(6)
  end

  it "records the signed-in member’s account email separately from a form question named email" do
    field = { "id" => "email", "type" => "text", "label" => "Team contact", "required" => false }
    event.update!(registration_form: definition.merge("fields" => [field]))
    contact = "team@example.com"
    submitted =
      payload.merge(email: contact, answers: { "email" => contact, "_accountEmail" => contact })
    post url, params: { invitee: { status: "going", registration: submitted.to_json } }
    expect(response).to have_http_status(:ok)
    expect(event.registrations.sole).to have_attributes(
      email: member.email,
      answers: {
        "email" => contact,
      },
    )
  end

  it "rejects an obsolete revision and an invalid choice without recording attendance" do
    old = payload.to_json
    event.update!(registration_form: definition.merge("title" => "New form"))
    post url, params: { invitee: { status: "going", registration: old } }
    expect(response).to have_http_status(:unprocessable_entity)
    post url,
         params: {
           invitee: {
             status: "going",
             registration:
               payload.merge(
                 revision: event.reload.registration_revision,
                 answers: answers.merge("track" => "missing"),
               ).to_json,
           },
         }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(event.invitees).to be_empty
    expect(event.registrations).to be_empty
  end

  it "rejects a single RSVP for a later occurrence without recording a registration" do
    event.update!(recurrence: "every_week")
    occurrence = event.calculate_next_occurrence_from(event.starts_at + 1.day).fetch(:starts_at)

    post url,
         params: {
           invitee: {
             status: "going",
             recurring: false,
             registration: payload.merge(occurrence: occurrence.iso8601).to_json,
           },
         }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body.fetch("errors")).to include(
      I18n.t("event_registration.future_single"),
    )
    expect(event.registrations).to be_empty
    expect(event.invitees).to be_empty
  end

  it "keeps the chosen occurrence and scope when an existing invitee registers" do
    event.update!(recurrence: "every_week")
    post url, params: { invitee: { status: "interested" } }
    occurrence = event.calculate_next_occurrence_from(event.starts_at + 1.day).fetch(:starts_at)
    put "/discourse-post-event/events/#{event.id}/invitees/#{event.invitees.sole.id}.json",
        params: {
          invitee: {
            status: "going",
            recurring: true,
            registration: payload.merge(occurrence: occurrence.iso8601).to_json,
          },
        }
    expect(response).to have_http_status(:ok)
    expect(event.invitees.sole).to be_going
    expect(event.registrations.sole).to have_attributes(
      occurrence_starts_at: occurrence,
      recurring: true,
    )
  end

  it "exports and withdraws a future registration on the topic for the selected occurrence" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"
    author = Fabricate(:admin)
    form = DiscourseEvents::Events::RegistrationForm.create!(definition:)
    start = 1.day.from_now.utc.change(sec: 0)
    series =
      create_post_with_event(
        author,
        %(end="#{(start + 1.hour).iso8601}" status="public" recurrence="every_week" registrationFormId="#{form.id}"),
        start,
      ).event
    title = series.post.topic.title
    occurrence = (start + 2.weeks).iso8601
    submission = {
      key: SecureRandom.uuid,
      revision: series.registration_revision,
      answers:,
      occurrence:,
    }
    post "/discourse-post-event/events/#{series.id}/invitees.json",
         params: {
           invitee: {
             status: "going",
             recurring: true,
             registration: submission.to_json,
           },
         }
    expect(response).to have_http_status(:ok)
    reports = Jobs::ReportEventRegistrations.new
    reports.execute(event_id: series.id)
    registration = series.registrations.sole
    expect(registration.report_post_id).to be_present
    revised = definition.deep_dup
    revised["fields"].first["label"] = "Revised track"
    form.update!(definition: revised)

    [start, start + 1.week].each do |date|
      freeze_time(date + 2.hours)
      Jobs::DiscourseCalendar::MonitorEventDates.new.execute({})
    end

    successor = Topic.find_by!(title:).first_post.event
    expect(successor.starts_at.utc.iso8601).to eq(occurrence)
    expect(successor.registration_form).to eq(definition)
    expect(successor.registered_for_current_occurrence?(member)).to be(true)
    expect(successor.registrations.sole.answers).to eq(answers)
    export = DiscourseEvents::Events::RegistrationExport.new(successor, author)
    expect(export.header.zip(export.each_row.to_a.sole).to_h).to include(
      "username" => member.username,
      "occurrence_starts_at" => occurrence,
      "Track" => "Design",
    )

    reports.execute(event_id: successor.id)
    expect(successor.reload.registration_topic_id).to be_nil
    delete "/discourse-post-event/events/#{successor.id}/invitees/#{successor.invitees.sole.id}.json"
    expect(response).to have_http_status(:ok)
    reports.execute(event_id: successor.id)
    expect(registration.reload).to have_attributes(event_id: successor.id, withdrawn_at: be_present)
    withdrawal = Post.find(registration.withdrawal_post_id)
    expect(withdrawal).to have_attributes(
      topic_id: successor.reload.registration_topic_id,
      action_code: "event_registration_withdrawn_unlinked",
    )
    expect(withdrawal.custom_fields).not_to have_key("action_code_path")
  end

  it "requires an explicit valid submission for either attendance operation" do
    post url, params: { invitee: { status: "going" } }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(event.invitees).to be_empty
    post url, params: { invitee: { status: "interested" } }
    expect(response).to have_http_status(:ok)
    invitee = event.invitees.sole
    put "/discourse-post-event/events/#{event.id}/invitees/#{invitee.id}.json",
        params: {
          invitee: {
            status: "going",
            registration: payload.merge(answers: answers.merge("consent" => false)).to_json,
          },
        }
    expect(response).to have_http_status(:unprocessable_entity)
    expect(invitee.reload.status).to eq(DiscourseEvents::Events::Invitee.statuses[:interested])
    expect(event.registrations).to be_empty
  end

  it "formats the host PM with a mention, local dates and answers that render literally" do
    question = {
      "id" => "notes",
      "type" => "textarea",
      "label" => "Notes | *extra*",
      "required" => false,
    }
    event.update!(
      registration_form: definition.merge("fields" => definition["fields"] + [question]),
    )
    category = Fabricate(:category)
    note =
      "@#{host.username} ##{category.slug} [link](https://example.com) ![image](/x.png) <b>bold</b> :smile:\nSecond | line"
    post url,
         params: {
           invitee: {
             status: "going",
             registration: payload.merge(answers: answers.merge("notes" => note)).to_json,
           },
         }
    expect(response).to have_http_status(:ok)

    Jobs::ReportEventRegistrations.new.execute(event_id: event.id)

    report = Post.find(event.registrations.sole.report_post_id)
    expect(report.raw).not_to include("**RSVP:**", "**Form:**")
    cooked = Nokogiri::HTML5.fragment(report.cooked)
    expect(cooked.css("a.mention").map(&:text)).to eq(["@#{member.username}"])
    expect(cooked.css("a:not(.mention)").map { |link| link["href"] }).to eq([event.post.url])
    expect(cooked.css(".discourse-local-date").size).to eq(2)
    expect(cooked.css("img, b")).to be_empty
    expect(cooked.css("td").map { |cell| cell.inner_html.delete("\u2060") }).to eq(
      [
        "Track",
        "Design",
        "I agree",
        "Yes",
        "Days",
        "Friday, Saturday",
        "Notes | *extra*",
        "@#{host.username} ##{category.slug} [link](https://example.com) ![image](/x.png) &lt;b&gt;bold&lt;/b&gt; :smile:<br>Second | line",
      ],
    )
  end

  it "marks withdrawn registrations in the host PM, its summary and the export" do
    second = Fabricate(:user)
    [member, second].each do |registrant|
      sign_in(registrant)
      post url,
           params: {
             invitee: {
               status: "going",
               registration: payload.merge(key: SecureRandom.uuid).to_json,
             },
           }
      expect(response).to have_http_status(:ok)
    end
    Jobs::ReportEventRegistrations.new.execute(event_id: event.id)

    delete "/discourse-post-event/events/#{event.id}/invitees/#{event.invitees.find_by(user: second).id}.json"
    expect(response).to have_http_status(:ok)
    sign_in(member)
    put "/discourse-post-event/events/#{event.id}/invitees/#{event.invitees.find_by(user: member).id}.json",
        params: {
          invitee: {
            status: "interested",
          },
        }
    expect(response).to have_http_status(:ok)
    expect(event.registrations.pluck(:withdrawn_at)).to all(be_present)
    2.times { Jobs::ReportEventRegistrations.new.execute(event_id: event.id) }

    topic = Topic.find(event.reload.registration_topic_id)
    expect(topic.first_post.raw).to include("**Registered:** 0", "**Withdrawn:** 2")
    registrations = event.registrations.order(:id)
    registrations.each do |registration|
      reply = Post.find(registration.report_post_id)
      expect(reply.raw).to start_with("**Withdrawn:** [date=")
      action = Post.find(registration.withdrawal_post_id)
      expect(action).to have_attributes(
        topic_id: topic.id,
        post_type: Post.types[:small_action],
        action_code: "event_registration_withdrawn",
      )
      expect(action.custom_fields).to include(
        "action_code_who" => registration.username,
        "action_code_path" => reply.url,
      )
    end
    expect(topic.posts.where(post_type: Post.types[:small_action]).count).to eq(2)

    csv = DiscourseEvents::Events::RegistrationExport.new(event, host)
    expect(csv.each_row.to_a.map { |row| row[4] }).to eq(
      registrations.map { |registration| registration.withdrawn_at.utc.iso8601 },
    )

    withdrawal = registrations.find_by(user_id: second.id).withdrawal_post_id
    PostOwnerChanger.new(
      topic_id: topic.id,
      post_ids: [withdrawal],
      new_owner: host,
      acting_user: Fabricate(:admin),
    ).change_owner!
    expect(Post.find(withdrawal).user).to eq(host)
    DiscourseEvents::Events::EraseRegistrations.call(second.id)
    action = Post.find(withdrawal)
    expect(action.action_code).to eq("event_registration_withdrawal_erased")
    expect(action.revisions).to be_empty
    expect(action.custom_fields.keys).not_to include("action_code_who", "action_code_path")
  end

  it "preserves earlier RSVPs when the member withdraws from a later occurrence" do
    event.update!(recurrence: "every_week")
    earlier =
      Fabricate(
        :event_registration,
        event:,
        member:,
        occurrence_starts_at: event.starts_at - 1.week,
      )
    superseded =
      Fabricate(
        :event_registration,
        event:,
        member:,
        occurrence_starts_at: event.starts_at - 2.weeks,
        recurring: true,
      )
    post url, params: { invitee: { status: "going", registration: payload.to_json } }
    expect(response).to have_http_status(:ok)
    current = event.registrations.last

    delete "/discourse-post-event/events/#{event.id}/invitees/#{event.invitees.sole.id}.json"
    expect(response).to have_http_status(:ok)
    expect(earlier.reload.withdrawn_at).to be_nil
    expect(superseded.reload.withdrawn_at).to be_nil
    expect(current.reload.withdrawn_at).to be_present
  end

  it "withdraws a continuing RSVP that began at an earlier occurrence" do
    event.update!(recurrence: "every_week")
    invitee =
      event.invitees.create!(
        user: member,
        status: DiscourseEvents::Events::Invitee.statuses[:going],
        recurring: true,
      )
    series =
      Fabricate(
        :event_registration,
        event:,
        member:,
        occurrence_starts_at: event.starts_at - 1.week,
        recurring: true,
      )
    delete "/discourse-post-event/events/#{event.id}/invitees/#{invitee.id}.json"
    expect(response).to have_http_status(:ok)
    expect(series.reload.withdrawn_at).to be_present
  end

  it "stores each submission once and reports it to the same private topic" do
    moderator = Fabricate(:moderator)
    SiteSetting.moderators_view_emails = true
    event.update!(recurrence: "every_week")
    event.update!(host_user_ids: [moderator.id])
    first = payload.to_json
    2.times do
      post url, params: { invitee: { status: "going", recurring: true, registration: first } }
      expect(response).to have_http_status(:ok)
    end
    registration = event.registrations.sole
    expect(registration).to have_attributes(
      username: member.username,
      email: member.email,
      answers:,
      recurring: true,
    )
    second = Fabricate(:user)
    sign_in(second)
    post url,
         params: {
           invitee: {
             status: "going",
             registration: payload.merge(key: SecureRandom.uuid).to_json,
           },
         }
    expect(response).to have_http_status(:ok)
    2.times { Jobs::ReportEventRegistrations.new.execute(event_id: event.id) }
    topic = Topic.find(event.reload.registration_topic_id)
    expect(topic).to be_private_message
    expect(topic.allowed_users.pluck(:id)).to include(*event.registration_host_ids)
    expect(topic.allowed_users).not_to include(member, second)
    submitted = registration.created_at.utc
    expect(topic.posts.order(:post_number).pluck(:raw)).to match(
      [
        a_string_matching(
          /\ARegistrations for .*\*\*Form:\*\* Workshop registration\n\*\*Registered:\*\* 2\z/m,
        ),
        a_string_including(
          "@#{member.username} registered for",
          "**RSVP:** This and future events",
          "| Track | Design |",
          %([date=#{submitted.strftime("%Y-%m-%d")} time=#{submitted.strftime("%H:%M:%S")} timezone="Etc/UTC"]),
        ),
        a_string_including("@#{second.username} registered for", "| Days | Friday\\, Saturday |"),
      ],
    )
    expect(topic.posts.pluck(:raw, :cooked).flatten.join).not_to match(
      /#{Regexp.escape(member.email)}|#{Regexp.escape(second.email)}/,
    )
    [host, moderator].each do |recipient|
      report = DiscourseEvents::Events::RegistrationExport.new(event, recipient)
      header = report.header
      expect(header).to end_with("Track", "I agree", "Days")
      expect(header).not_to include("email")
      rows = report.each_row.to_a
      expect(rows.map(&:first)).to contain_exactly(member.username, second.username)
      expect(rows.flatten).not_to include(member.email, second.email)
      expect(rows.map(&:length).uniq).to eq([header.size])
      expect(rows.map(&:last).uniq).to eq(["Friday, Saturday"])
    end
    admin = Fabricate(:admin)
    event.update!(host_user_ids: [admin.id])
    admin_report = DiscourseEvents::Events::RegistrationExport.new(event, admin)
    expect(admin_report.header).to start_with("username", "email", "submitted_at")
    expect(admin_report.each_row.to_a.map(&:second)).to contain_exactly(member.email, second.email)
    event.update!(host_user_ids: [])
    expect(topic.reload.allowed_users.pluck(:id)).to contain_exactly(
      host.id,
      Discourse.system_user.id,
    )
    expect(member.guardian.can_export_entity?("event_registrations", nil, id: event.id)).to eq(
      false,
    )
  end
end
