# frozen_string_literal: true

RSpec.describe "Delegated recurring Event editing" do
  fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:editor) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:category)

  let!(:source_post) do
    PostCreator.create!(
      author,
      title: "Shared wiki meeting",
      category: category.id,
      raw: "Original shared wiki notes.",
    )
  end

  let(:event_raw) do
    starts_at = 7.days.from_now.utc.change(sec: 0)
    ends_at = starts_at + 1.hour

    <<~RAW.chomp
      [event start="#{starts_at.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
      Shared meeting notes.
      [/event]
    RAW
  end

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s
    SiteSetting.edit_wiki_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
    SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s

    expect(PostRevisor.new(source_post).revise!(author, { wiki: true }, bypass_bump: true)).to eq(
      true,
    )
  end

  def submit_edit(user, raw)
    sign_in(user)
    put "/posts/#{source_post.id}.json", params: { post: { raw: raw } }
  end

  it "allows a wiki editor to introduce a recurring Event" do
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)

    submit_edit(editor, event_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")
    expect(source_post.last_editor_id).to eq(editor.id)
    expect(source_post.user_id).to eq(author.id)
  end

  it "rejects establishing successor-topic recurrence by a wiki editor in a reply-only category" do
    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)
    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)

    original_raw = source_post.raw

    submit_edit(editor, event_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.raw).to eq(original_raw)
    expect(source_post.event).to be_nil
  end

  it "requires topic-create permission from the initiating editor rather than the displayed author" do
    topic_creators = Fabricate(:group)
    topic_creators.add(author)

    category.set_permissions(
      "everyone" => :create_post,
      "staff" => :full,
      topic_creators.name => :full,
    )
    category.save!

    expect(author.guardian.can_create_topic_on_category?(category)).to eq(true)
    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)

    submit_edit(editor, event_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event).to be_nil
  end

  it "preserves established recurrence after the editor loses topic-create permission" do
    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(true)

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")

    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)

    edited_raw = source_post.raw.sub("Shared meeting notes.", "Updated meeting notes.")

    submit_edit(editor, edited_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")
    expect(source_post.raw).to include("Updated meeting notes.")

    event_date = source_post.event.event_dates.pending.first
    freeze_time(event_date.ends_at + 1.hour)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.to change(
      Topic,
      :count,
    ).by(1)

    expect(event_date.reload.finished_at).to be_present
  end

  it "requires topic-create permission for an explicit create-next override under a reuse-topic default" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"

    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)

    create_next_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic"',
      )

    submit_edit(editor, create_next_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event).to be_nil
  end

  it "allows an explicit reuse-topic override under a create-next site default without topic-create permission" do
    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)

    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurrence: "every_week",
      recurring_topic_mode: "reuse_topic",
    )
  end

  it "requires renewed topic-create permission when switching an established reuse-topic series to create-next" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"

    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurrence: "every_week",
      recurring_topic_mode: "reuse_topic",
    )

    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)

    create_next_raw =
      source_post.raw.sub(
        'recurringTopicMode="reuse_topic"',
        'recurringTopicMode="create_next_topic"',
      )

    submit_edit(editor, create_next_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event.recurring_topic_mode).to eq("reuse_topic")
    expect(source_post.raw).to eq(reuse_raw)
  end

  it "records the editor who establishes a recurring topic mode override" do
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurring_topic_mode: "reuse_topic",
      recurring_topic_mode_overridden_by_id: editor.id,
    )
  end

  it "records the editor who changes an existing recurring topic mode override" do
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)
    expect(response).to have_http_status(:ok)

    source_post.reload.event.update_column(:recurring_topic_mode_overridden_by_id, editor.id)

    create_next_raw =
      source_post.raw.sub(
        'recurringTopicMode="reuse_topic"',
        'recurringTopicMode="create_next_topic"',
      )

    submit_edit(author, create_next_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_overridden_by_id: author.id,
    )
  end

  it "clears recurring topic mode provenance when the override is removed" do
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)
    expect(response).to have_http_status(:ok)

    source_post.reload.event.update_column(:recurring_topic_mode_overridden_by_id, editor.id)

    inherited_raw = source_post.raw.sub(' recurringTopicMode="reuse_topic"', "")

    submit_edit(editor, inherited_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurring_topic_mode: nil,
      recurring_topic_mode_overridden_by_id: nil,
    )
  end

  it "preserves recurring topic mode provenance during an ordinary Event edit" do
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)
    expect(response).to have_http_status(:ok)

    source_post.reload.event.update_column(:recurring_topic_mode_overridden_by_id, editor.id)

    edited_raw =
      source_post.raw.sub("Shared meeting notes.", "Author-updated shared meeting notes.")

    submit_edit(author, edited_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurring_topic_mode: "reuse_topic",
      recurring_topic_mode_overridden_by_id: editor.id,
    )
  end

  it "rejects adding a per-Event recurring topic mode override without override permission" do
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:admins].to_s

    override_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    expect(editor.guardian.can_override_discourse_post_event_recurring_topic_mode?).to eq(false)

    submit_edit(editor, override_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event).to be_nil
  end

  it "rejects changing an existing recurring topic mode override after override permission is lost" do
    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurring_topic_mode).to eq("reuse_topic")

    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:admins].to_s

    expect(editor.guardian.can_override_discourse_post_event_recurring_topic_mode?).to eq(false)

    create_next_raw =
      source_post.raw.sub(
        'recurringTopicMode="reuse_topic"',
        'recurringTopicMode="create_next_topic"',
      )

    submit_edit(editor, create_next_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event.recurring_topic_mode).to eq("reuse_topic")
    expect(source_post.raw).to eq(reuse_raw)
  end

  it "rejects removing an existing recurring topic mode override after override permission is lost" do
    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)
    expect(response).to have_http_status(:ok)

    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:admins].to_s

    inherited_raw = source_post.reload.raw.sub(' recurringTopicMode="reuse_topic"', "")

    submit_edit(editor, inherited_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event.recurring_topic_mode).to eq("reuse_topic")
    expect(source_post.raw).to eq(reuse_raw)
  end

  it "allows ordinary Event edits after recurring topic mode override permission is lost" do
    reuse_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic"',
      )

    submit_edit(editor, reuse_raw)
    expect(response).to have_http_status(:ok)

    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:admins].to_s

    edited_raw =
      source_post.reload.raw.sub("Shared meeting notes.", "Updated shared meeting notes.")

    submit_edit(editor, edited_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurring_topic_mode).to eq("reuse_topic")
    expect(source_post.raw).to include("Updated shared meeting notes.")
  end

  it "defaults a temporary override to notifying on site-default changes" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    create_next_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, create_next_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: true,
      recurring_topic_mode_notify_on_site_default_change: true,
    )
  end

  it "allows a temporary override to opt out of site-default change notifications" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    create_next_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true" recurringTopicModeNotifyOnSiteDefaultChange="false"',
      )

    submit_edit(editor, create_next_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurring_topic_mode_notify_on_site_default_change).to eq(false)
  end

  it "rejects notification opt-out for a persistent override" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    create_next_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeNotifyOnSiteDefaultChange="false"',
      )

    submit_edit(editor, create_next_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event).to be_nil
  end

  it "rejects changing the notification preference by someone other than the override owner" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    create_next_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, create_next_raw)
    expect(response).to have_http_status(:ok)

    event = source_post.reload.event
    expect(event.recurring_topic_mode_overridden_by_id).to eq(editor.id)
    expect(event.recurring_topic_mode_notify_on_site_default_change).to eq(true)

    opted_out_raw =
      source_post.raw.sub(
        ' recurringTopicModeResetOnSuccessor="true"',
        ' recurringTopicModeResetOnSuccessor="true" recurringTopicModeNotifyOnSiteDefaultChange="false"',
      )

    submit_edit(author, opted_out_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event.recurring_topic_mode_notify_on_site_default_change).to eq(true)
  end

  it "allows the recorded override owner to change the notification preference" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    create_next_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, create_next_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurring_topic_mode_overridden_by_id).to eq(editor.id)

    opted_out_raw =
      source_post.raw.sub(
        ' recurringTopicModeResetOnSuccessor="true"',
        ' recurringTopicModeResetOnSuccessor="true" recurringTopicModeNotifyOnSiteDefaultChange="false"',
      )

    submit_edit(editor, opted_out_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurring_topic_mode_notify_on_site_default_change).to eq(false)
  end

  it "allows members of the override group to enable reset-on-successor" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    create_next_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic"',
      )

    submit_edit(editor, create_next_raw)
    expect(response).to have_http_status(:ok)

    reset_raw =
      source_post.reload.raw.sub(
        'recurringTopicMode="create_next_topic"',
        'recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, reset_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurring_topic_mode_reset_on_successor).to eq(true)
  end

  it "rejects reset-on-successor without an explicit create-next override" do
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reset_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="reuse_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, reset_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.event).to be_nil
  end

  it "allows configured groups to reset an explicit override on the successor" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reset_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, reset_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurring_topic_mode).to eq("create_next_topic")
    expect(source_post.event.recurring_topic_mode_reset_on_successor).to eq(true)
  end

  it "preserves reset-on-successor during ordinary edits after reset permission is lost" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reset_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, reset_raw)
    expect(response).to have_http_status(:ok)

    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:admins].to_s

    edited_raw =
      source_post.reload.raw.sub("Shared meeting notes.", "Updated shared meeting notes.")

    submit_edit(editor, edited_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: true,
    )
    expect(source_post.raw).to include('recurringTopicModeResetOnSuccessor="true"')
  end

  it "rejects removing reset-on-successor after reset permission is lost" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reset_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, reset_raw)
    expect(response).to have_http_status(:ok)

    persisted_raw = source_post.reload.raw

    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:admins].to_s

    removed_raw = persisted_raw.sub(' recurringTopicModeResetOnSuccessor="true"', "")

    submit_edit(editor, removed_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.raw).to eq(persisted_raw)
    expect(source_post.event.recurring_topic_mode_reset_on_successor).to eq(true)
  end

  it "preserves reset-on-successor while recurrence is disabled and re-enabled" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups =
      Group::AUTO_GROUPS[:trust_level_0].to_s

    reset_raw =
      event_raw.sub(
        ' recurrence="every_week"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic" recurringTopicModeResetOnSuccessor="true"',
      )

    submit_edit(editor, reset_raw)
    expect(response).to have_http_status(:ok)

    disabled_raw = source_post.reload.raw.sub(' recurrence="every_week"', "")

    submit_edit(editor, disabled_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurrence: nil,
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: true,
    )

    reenabled_raw =
      source_post.raw.sub(
        ' recurringTopicMode="create_next_topic"',
        ' recurrence="every_week" recurringTopicMode="create_next_topic"',
      )

    submit_edit(editor, reenabled_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event).to have_attributes(
      recurrence: "every_week",
      recurring_topic_mode: "create_next_topic",
      recurring_topic_mode_reset_on_successor: true,
    )
  end

  it "allows recurrence under reuse_topic in a reply-only category" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"

    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)

    submit_edit(editor, event_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")
  end

  it "allows existing recurrence to create successors after an administrator enables successor-topic mode" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"

    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)
    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)

    submit_edit(editor, event_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")

    original_topic_id = source_post.topic_id
    original_title = source_post.topic.title
    event_date = source_post.event.event_dates.pending.first

    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"

    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)

    freeze_time(event_date.ends_at + 1.hour)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.to change(
      Topic,
      :count,
    ).by(1)

    successor = Topic.where(title: original_title).where.not(id: original_topic_id).sole

    expect(successor.first_post.user_id).to eq(author.id)
    expect(successor.first_post.event.recurrence).to eq("every_week")
    expect(event_date.reload.finished_at).to be_present
    expect(source_post.reload.event.recurrence).to be_nil
  end

  it "requires renewed authorization to reactivate a completed recurring series" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"
    SiteSetting.post_edit_time_limit = 0

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:ok)

    job = Jobs::DiscourseCalendar::MonitorEventDates.new
    occurrence = source_post.reload.event.event_dates.pending.sole

    freeze_time(occurrence.ends_at + 1.hour)
    job.execute({})

    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"

    occurrence = source_post.reload.event.event_dates.pending.sole
    freeze_time(occurrence.ends_at + 1.hour)

    expect { job.execute({}) }.to change(Topic, :count).by(1)

    source_post.reload

    expect(source_post.event.recurrence).to eq("every_week")
    expect(source_post.event).to be_expired
    expect(source_post.event.event_dates.pending).to be_empty

    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_edit_post?(source_post)).to eq(true)
    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)

    edited_raw = source_post.raw.sub("Shared meeting notes.", "Archived meeting notes.")

    submit_edit(editor, edited_raw)
    expect(response).to have_http_status(:ok)

    archived_raw = source_post.reload.raw
    expect(source_post.event.event_dates.pending).to be_empty

    reactivated_raw =
      archived_raw.gsub(/\s+(?:recurrenceUntil|recurrence-until)=(?:"[^"]*"|[^\s\]]+)/, "")

    expect(reactivated_raw).not_to eq(archived_raw)

    submit_edit(editor, reactivated_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.raw).to eq(archived_raw)
    expect(source_post.event.event_dates.pending).to be_empty

    extended_raw =
      archived_raw.sub(
        /(?:recurrenceUntil|recurrence-until)=(?:"[^"]*"|[^\s\]]+)/,
        "recurrence-until=#{1.month.from_now.iso8601}",
      )

    expect(extended_raw).not_to eq(archived_raw)

    submit_edit(editor, extended_raw)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(source_post.reload.raw).to eq(archived_raw)
  end

  it "rejects enabling recurrence on a standalone Event without topic-create permission" do
    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)
    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)

    standalone_raw = event_raw.sub(' recurrence="every_week"', "")

    submit_edit(editor, standalone_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to be_nil

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:unprocessable_entity)

    expect(source_post.reload.raw).to eq(standalone_raw)
    expect(source_post.event.recurrence).to be_nil
  end

  it "requires renewed authorization when recurrence is disabled and re-enabled" do
    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(true)

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")

    category.set_permissions(everyone: :create_post, staff: :full)
    category.save!

    expect(editor.guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)

    standalone_raw = event_raw.sub(' recurrence="every_week"', "")

    submit_edit(editor, standalone_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to be_nil

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:unprocessable_entity)

    expect(source_post.reload.raw).to eq(standalone_raw)
    expect(source_post.event.recurrence).to be_nil
  end

  it "allows the author to enable recurrence on an editor's standalone Event" do
    standalone_raw = event_raw.sub(' recurrence="every_week"', "")

    submit_edit(editor, standalone_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to be_nil

    submit_edit(author, event_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")
  end

  it "allows an authorised wiki editor to enable recurrence on an existing Event" do
    standalone_raw = event_raw.sub(' recurrence="every_week"', "")

    submit_edit(editor, standalone_raw)
    expect(response).to have_http_status(:ok)

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")
  end

  it "allows the original author to create recurrence" do
    submit_edit(author, event_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")
  end

  it "preserves delegated recurring Event creation under reuse_topic" do
    SiteSetting.discourse_post_event_recurring_topic_mode = "reuse_topic"

    submit_edit(editor, event_raw)

    expect(response).to have_http_status(:ok)
    expect(source_post.reload.event.recurrence).to eq("every_week")
  end

  it "defers recurring rollover when the authorised wiki editor is subsequently suspended" do
    event_editors = Fabricate(:group)
    event_editors.add(editor)

    SiteSetting.edit_wiki_post_allowed_groups = event_editors.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = event_editors.id.to_s

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:ok)

    source_post.reload

    expect(source_post.user_id).to eq(author.id)
    expect(source_post.rendering_user_id).to eq(editor.id)
    expect(source_post.event.recurrence).to eq("every_week")

    event_date = source_post.event.event_dates.pending.first
    original_raw = source_post.raw
    original_title = source_post.topic.title

    editor.update_columns(suspended_till: 1.year.from_now)

    expect(editor.reload.suspended?).to eq(true)
    expect(author.reload.suspended?).to eq(false)
    expect(source_post.reload.hidden?).to eq(false)
    expect(source_post.topic.reload.visible?).to eq(true)

    freeze_time(event_date.ends_at + 1.hour)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.not_to change(
      Topic,
      :count,
    )

    expect(event_date.reload.finished_at).to be_nil
    expect(source_post.reload.raw).to eq(original_raw)
    expect(source_post.topic.reload.title).to eq(original_title)
    expect(source_post.event.recurrence).to eq("every_week")

    editor.update_columns(suspended_till: nil)
    expect(editor.reload.suspended?).to eq(false)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.to change(
      Topic,
      :count,
    ).by(1)

    expect(event_date.reload.finished_at).to be_present
    expect(source_post.reload.event.recurrence).to be_nil

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.not_to change(
      Topic,
      :count,
    )
  end

  it "defers recurring rollover when the authorised wiki editor is subsequently silenced" do
    event_editors = Fabricate(:group)
    event_editors.add(editor)

    SiteSetting.edit_wiki_post_allowed_groups = event_editors.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = event_editors.id.to_s

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:ok)

    source_post.reload

    expect(source_post.user_id).to eq(author.id)
    expect(source_post.rendering_user_id).to eq(editor.id)
    expect(source_post.event.recurrence).to eq("every_week")

    event_date = source_post.event.event_dates.pending.first
    original_raw = source_post.raw
    original_title = source_post.topic.title

    expect(UserSilencer.silence(editor, nil, keep_posts: true)).to eq(true)

    expect(editor.reload.silenced?).to eq(true)
    expect(author.reload.silenced?).to eq(false)
    expect(source_post.reload.hidden?).to eq(false)
    expect(source_post.topic.reload.visible?).to eq(true)

    freeze_time(event_date.ends_at + 1.hour)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.not_to change(
      Topic,
      :count,
    )

    expect(event_date.reload.finished_at).to be_nil
    expect(source_post.reload.raw).to eq(original_raw)
    expect(source_post.topic.reload.title).to eq(original_title)
    expect(source_post.event.recurrence).to eq("every_week")

    UserSilencer.unsilence(editor)
    expect(editor.reload.silenced?).to eq(false)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.to change(
      Topic,
      :count,
    ).by(1)

    expect(event_date.reload.finished_at).to be_present
    expect(source_post.reload.event.recurrence).to be_nil

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.not_to change(
      Topic,
      :count,
    )
  end

  it "defers recurring rollover when the authorised wiki editor is subsequently staged" do
    event_editors = Fabricate(:group)
    event_editors.add(editor)

    SiteSetting.edit_wiki_post_allowed_groups = event_editors.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = event_editors.id.to_s

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)

    submit_edit(editor, event_raw)
    expect(response).to have_http_status(:ok)

    source_post.reload

    expect(source_post.user_id).to eq(author.id)
    expect(source_post.rendering_user_id).to eq(editor.id)
    expect(source_post.event.recurrence).to eq("every_week")

    event_date = source_post.event.event_dates.pending.first
    original_raw = source_post.raw
    original_title = source_post.topic.title

    editor.update_columns(staged: true)

    expect(editor.reload.staged?).to eq(true)
    expect(author.reload.staged?).to eq(false)
    expect(source_post.reload.hidden?).to eq(false)
    expect(source_post.topic.reload.visible?).to eq(true)

    freeze_time(event_date.ends_at + 1.hour)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.not_to change(
      Topic,
      :count,
    )

    expect(event_date.reload.finished_at).to be_nil
    expect(source_post.reload.raw).to eq(original_raw)
    expect(source_post.topic.reload.title).to eq(original_title)
    expect(source_post.event.recurrence).to eq("every_week")
  end

  it "keeps an established recurrence after the authorised editor is offboarded" do
    admin = Fabricate(:admin, refresh_auto_groups: true)
    event_editors = Fabricate(:group)
    event_editors.add(editor)

    SiteSetting.edit_wiki_post_allowed_groups = event_editors.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = event_editors.id.to_s

    Jobs.run_immediately!
    PostActionNotifier.enable

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)

    edited_type = Notification.types[:edited]

    expect { submit_edit(editor, event_raw) }.to change {
      author.notifications.where(notification_type: edited_type).count
    }.by(1)

    expect(response).to have_http_status(:ok)

    source_post.reload
    original_topic_id = source_post.topic_id
    original_title = source_post.topic.title
    event_date = source_post.event.event_dates.pending.first

    revision = source_post.post_revisions.where(user_id: editor.id).order(:number).last
    expect(revision).to be_present
    expect(revision.modifications.fetch("raw").last).to include('recurrence="every_week"')

    notification = author.notifications.where(notification_type: edited_type).order(:id).last
    expect(notification.topic_id).to eq(source_post.topic_id)
    expect(JSON.parse(notification.data).fetch("revision_number")).to eq(revision.number)

    # Offboarding removes the editor's ability to make future changes, but
    # does not retroactively revoke an Event they were authorised to add.
    event_editors.remove(editor)
    UserDeactivator.deactivate(admin.guardian, editor)

    expect(editor.reload.active?).to eq(false)
    expect(event_editors.users.where(id: editor.id)).not_to exist
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(false)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(false)

    freeze_time(event_date.ends_at + 1.hour)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.to change(
      Topic,
      :count,
    ).by(1)

    successor = Topic.where(title: original_title).where.not(id: original_topic_id).sole

    successor_post = successor.first_post.reload

    expect(successor_post.user_id).to eq(author.id)
    expect(successor_post.raw).to include("Shared meeting notes.")
    expect(successor_post.event.recurrence).to eq("every_week")

    expect(event_date.reload.finished_at).to be_present
    expect(source_post.reload.event.recurrence).to be_nil

    # The historical revision remains attributable to the offboarded editor.
    expect(source_post.post_revisions.where(id: revision.id, user_id: editor.id)).to exist
  end

  it "keeps an established recurrence after the authorised editor loses ordinary permissions" do
    event_editors = Fabricate(:group)
    event_editors.add(editor)

    SiteSetting.edit_wiki_post_allowed_groups = event_editors.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = event_editors.id.to_s

    Jobs.run_immediately!
    PostActionNotifier.enable

    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(true)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(true)

    edited_type = Notification.types[:edited]

    expect { submit_edit(editor, event_raw) }.to change {
      author.notifications.where(notification_type: edited_type).count
    }.by(1)

    expect(response).to have_http_status(:ok)

    source_post.reload
    original_topic_id = source_post.topic_id
    original_title = source_post.topic.title
    event_date = source_post.event.event_dates.pending.first

    revision = source_post.post_revisions.where(user_id: editor.id).order(:number).last
    expect(revision).to be_present
    expect(revision.modifications.fetch("raw").last).to include('recurrence="every_week"')

    notification = author.notifications.where(notification_type: edited_type).order(:id).last
    expect(notification.topic_id).to eq(source_post.topic_id)
    expect(JSON.parse(notification.data).fetch("revision_number")).to eq(revision.number)

    # Removing permissions removes the editor's ability to make future changes, but
    # does not retroactively revoke an Event they were authorised to add.
    event_editors.remove(editor)

    expect(editor.reload.active?).to eq(true)
    expect(event_editors.users.where(id: editor.id)).not_to exist
    expect(editor.guardian.can_edit_post?(source_post.reload)).to eq(false)
    expect(editor.guardian.can_create_discourse_post_event?).to eq(false)

    freeze_time(event_date.ends_at + 1.hour)

    expect do Jobs::DiscourseCalendar::MonitorEventDates.new.execute({}) end.to change(
      Topic,
      :count,
    ).by(1)

    successor = Topic.where(title: original_title).where.not(id: original_topic_id).sole

    successor_post = successor.first_post.reload

    expect(successor_post.user_id).to eq(author.id)
    expect(successor_post.raw).to include("Shared meeting notes.")
    expect(successor_post.event.recurrence).to eq("every_week")

    expect(event_date.reload.finished_at).to be_present
    expect(source_post.reload.event.recurrence).to be_nil

    # The historical revision remains attributable to the previously authorised editor.
    expect(source_post.post_revisions.where(id: revision.id, user_id: editor.id)).to exist
  end

  it "notifies the original author of the editor and exact Event revision" do
    Jobs.run_immediately!
    PostActionNotifier.enable

    edited_type = Notification.types[:edited]

    expect { submit_edit(editor, event_raw) }.to change {
      author.notifications.where(notification_type: edited_type).count
    }.by(1)

    expect(response).to have_http_status(:ok)

    revision = source_post.reload.post_revisions.where(user_id: editor.id).order(:number).last

    expect(revision).to be_present

    raw_changes = revision.modifications.fetch("raw")
    expect(raw_changes.first).not_to include("[event")
    expect(raw_changes.last).to include('recurrence="every_week"')

    notification = author.notifications.where(notification_type: edited_type).order(:id).last

    expect(notification.topic_id).to eq(source_post.topic_id)
    expect(notification.post_number).to eq(1)
    expect(notification.read).to eq(false)

    data = JSON.parse(notification.data)
    expect(data.fetch("display_username")).to eq(editor.username)
    expect(data.fetch("revision_number")).to eq(revision.number)
    expect(author.guardian.can_view_edit_history?(source_post)).to eq(true)
  end
end
