# frozen_string_literal: true

describe PostSerializer do
  before do
    Jobs.run_immediately!
    SiteSetting.discourse_events_enabled = true
  end

  it "includes calendar events" do
    calendar_post = create_post(raw: "[calendar]\n[/calendar]")

    freeze_time Date.new(2018, 5, 1)
    create_post(topic: calendar_post.topic, raw: 'Rome [date="2018-06-05" time="10:20:00"]')

    json = PostSerializer.new(calendar_post, scope: Guardian.new).as_json
    expect(json[:post][:calendar_details].size).to eq(1)
  end

  it "only includes calendar events from posts the viewer can see, excluding whispers" do
    whisperer = Fabricate(:user)
    SiteSetting.whispers_allowed_groups = Fabricate(:group, users: [whisperer]).id.to_s
    calendar_post = create_post(raw: "[calendar]\n[/calendar]")
    public_post = create_post(topic: calendar_post.topic, raw: 'Lunch [date="2018-06-05"]')
    hidden_post = create_post(topic: calendar_post.topic, raw: 'Dinner [date="2018-06-06"]')
    hidden_post.update_columns(hidden: true)
    whisper =
      create_post(
        topic: calendar_post.topic,
        user: whisperer,
        raw: "Secret staff note",
        post_type: Post.types[:whisper],
      )
    Fabricate(
      :calendar_event,
      topic: whisper.topic,
      post: whisper,
      post_number: whisper.post_number,
      user: whisperer,
    )

    json = PostSerializer.new(calendar_post.reload, scope: whisperer.guardian).as_json

    expect(json[:post][:calendar_details].map { |event| event[:post_number] }).to contain_exactly(
      public_post.post_number,
    )
  end

  it "includes group timezones" do
    admin = Fabricate(:admin, refresh_auto_groups: true)

    calendar_post =
      create_post(
        raw:
          "[timezones group=\"admins\"]\n[/timezones]\n\n[timezones group=\"trust_level_0\"]\n[/timezones]",
      )

    json = PostSerializer.new(calendar_post.reload, scope: admin.guardian).as_json
    expect(json[:post][:group_timezones]["admins"].count).to eq(1)
    expect(json[:post][:group_timezones]["trust_level_0"].count).to eq(2)
  end

  it "excludes group timezones the viewer is not allowed to see" do
    Fabricate(:admin, refresh_auto_groups: true)

    calendar_post =
      create_post(
        raw:
          "[timezones group=\"admins\"]\n[/timezones]\n\n[timezones group=\"trust_level_0\"]\n[/timezones]",
      )

    json = PostSerializer.new(calendar_post.reload, scope: Guardian.new).as_json
    expect(json[:post][:group_timezones]).to eq({})
  end

  it "groups calendar events correctly" do
    user = Fabricate(:user)
    user.upsert_custom_fields(DiscourseEvents::REGION_CUSTOM_FIELD => "ar")
    user.user_option.update!(timezone: "America/Buenos_Aires")

    user2 = Fabricate(:user)
    user2.upsert_custom_fields(DiscourseEvents::REGION_CUSTOM_FIELD => "ar")
    user2.user_option.update!(timezone: "America/Buenos_Aires")

    post = create_post(raw: "[calendar]\n[/calendar]")
    SiteSetting.holiday_calendar_topic_id = post.topic.id

    freeze_time Date.new(2021, 4, 1)
    Jobs::DiscourseCalendar::CreateHolidayEvents.new.execute({})

    json = PostSerializer.new(post.reload, scope: Guardian.new).as_json
    expect(
      json[:post][:calendar_details].map { |x| { x[:from].year => x[:name] } },
    ).to contain_exactly(
      { 2021 => "Día del Veterano y de los Caídos en la Guerra de Malvinas, Viernes Santo" },
      { 2021 => "Feriado con fines turísticos" },
      { 2021 => "Día de la Revolución de Mayo" },
      { 2021 => "Paso a la Inmortalidad del General Martín Miguel de Güemes" },
      { 2021 => "Día de la Independencia" },
      { 2021 => "Paso a la Inmortalidad del General José de San Martín" },
    )
    expect(json[:post][:calendar_details].map { |x| x[:users] }).to all(
      contain_exactly(
        { username: user.username, timezone: "America/Buenos_Aires" },
        { username: user2.username, timezone: "America/Buenos_Aires" },
      ),
    )

    freeze_time Date.new(2022, 4, 1)
    Jobs::DiscourseCalendar::CreateHolidayEvents.new.execute({})

    json = PostSerializer.new(post.reload, scope: Guardian.new).as_json
    expect(json[:post][:calendar_details].map { |x| { x[:from].year => x[:name] } }).to include(
      { 2022 => "Viernes Santo" },
      { 2022 => "Día de la Revolución de Mayo" },
      { 2022 => "Día de la Bandera, Paso a la Inmortalidad del General Martín Miguel de Güemes" },
      { 2022 => "Paso a la Inmortalidad del General José de San Martín" },
    )
  end
end
