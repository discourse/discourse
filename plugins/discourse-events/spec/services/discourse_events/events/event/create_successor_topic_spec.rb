# frozen_string_literal: true

RSpec.describe DiscourseEvents::Events::Event::CreateSuccessorTopic do
  fab!(:author) { Fabricate(:user, admin: true, refresh_auto_groups: true) }
  fab!(:category, :category)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.discourse_post_event_recurring_topic_mode = "create_next_topic"
  end

  it "rejects an unknown occurrence via a model failure" do
    result = described_class.call(params: { event_date_id: 0 })

    expect(result).to fail_to_find_a_model(:event_date)
  end

  it "refuses to republish a source with no original author" do
    source_post = instance_double(Post, topic: instance_double(Topic), user: nil)
    event = instance_double(DiscourseEvents::Events::Event, post: source_post)

    expect(described_class.rollover_allowed?(event)).to eq(false)
  end

  it "rejects a hidden source post via its rollover policy" do
    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    post =
      PostCreator.create!(
        author,
        title: "Ineligible recurring event",
        category: category.id,
        raw: <<~RAW,
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
          Meeting notes.
          [/event]
        RAW
      )
    event_date = post.reload.event.event_dates.pending.first
    original_raw = post.raw
    post.update_columns(hidden: true)

    result = described_class.call(params: { event_date_id: event_date.id })

    expect(result).to fail_a_policy(:rollover_allowed)
    expect(post.reload.raw).to eq(original_raw)
    expect(event_date.reload.finished_at).to be_nil
  end

  it "allows an authorised wiki editor to establish recurrence without topic creation permission" do
    event_author = Fabricate(:user, refresh_auto_groups: true)
    editor = Fabricate(:user, refresh_auto_groups: true)

    author_group = Fabricate(:group, users: [event_author])
    editor_group = Fabricate(:group, users: [editor])

    restricted_category = Fabricate(:category)
    restricted_category.set_permissions(
      author_group.name => :full,
      editor_group.name => :create_post,
    )
    restricted_category.save!

    SiteSetting.edit_wiki_post_allowed_groups = editor_group.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = editor_group.id.to_s

    expect(event_author.guardian.can_create_topic_on_category?(restricted_category)).to eq(true)
    expect(editor.guardian.can_create_topic_on_category?(restricted_category)).to eq(false)

    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Delegated recurrence in reply-only category"

    post =
      PostCreator.create!(
        event_author,
        title:,
        category: restricted_category.id,
        raw: "Original wiki meeting notes.",
      )

    expect(PostRevisor.new(post).revise!(event_author, { wiki: true }, bypass_bump: true)).to eq(
      true,
    )

    recurring_raw = <<~RAW
      [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
      Recurrence added by the authorised wiki editor.
      [/event]
    RAW

    expect(PostRevisor.new(post).revise!(editor, { raw: recurring_raw }, bypass_bump: true)).to eq(
      true,
    )

    post.reload
    event_date = post.event.event_dates.pending.first

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole

    expect(successor.user_id).to eq(event_author.id)
    expect(successor.first_post.reload.event.recurrence).to eq("every_week")
  end

  it "allows rollover when the author loses topic creation permission but the editor retains it" do
    event_author = Fabricate(:user, refresh_auto_groups: true)
    editor = Fabricate(:user, refresh_auto_groups: true)

    author_group = Fabricate(:group, users: [event_author])
    editor_group = Fabricate(:group, users: [editor])

    restricted_category = Fabricate(:category)
    restricted_category.set_permissions(author_group.name => :full, editor_group.name => :full)
    restricted_category.save!

    SiteSetting.edit_wiki_post_allowed_groups = editor_group.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = editor_group.id.to_s

    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Delegated recurrence after author permission loss"

    post =
      PostCreator.create!(
        event_author,
        title:,
        category: restricted_category.id,
        raw: "Original wiki meeting notes.",
      )

    expect(PostRevisor.new(post).revise!(event_author, { wiki: true }, bypass_bump: true)).to eq(
      true,
    )

    recurring_raw = <<~RAW
      [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
      Recurrence added by an editor who may create topics.
      [/event]
    RAW

    expect(PostRevisor.new(post).revise!(editor, { raw: recurring_raw }, bypass_bump: true)).to eq(
      true,
    )

    post.reload
    event_date = post.event.event_dates.pending.first

    expect(post.rendering_user_id).to eq(editor.id)
    expect(editor.guardian.can_create_topic_on_category?(restricted_category)).to eq(true)

    # The author later loses topic-create permission but retains access and
    # reply permission. The editor responsible for the recurring raw still
    # has permission to create topics in this category.
    restricted_category.set_permissions(
      author_group.name => :create_post,
      editor_group.name => :full,
    )
    restricted_category.save!

    expect(event_author.guardian.can_see?(post.topic.reload)).to eq(true)
    expect(event_author.guardian.can_create_topic_on_category?(restricted_category)).to eq(false)
    expect(editor.guardian.can_create_topic_on_category?(restricted_category)).to eq(true)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    successor_post = successor.first_post.reload

    expect(successor_post.user_id).to eq(event_author.id)
    expect(successor_post.event.recurrence).to eq("every_week")
    expect(successor_post.rendering_user_id).to eq(editor.id)
  end

  it "refuses rollover when the original author can no longer create topics in the category" do
    event_author = Fabricate(:user, refresh_auto_groups: true)
    editor = Fabricate(:user, refresh_auto_groups: true)

    author_group = Fabricate(:group, users: [event_author])
    editor_group = Fabricate(:group, users: [editor])

    restricted_category = Fabricate(:category)
    restricted_category.set_permissions(
      author_group.name => :full,
      editor_group.name => :create_post,
    )
    restricted_category.save!

    SiteSetting.edit_wiki_post_allowed_groups = editor_group.id.to_s
    SiteSetting.discourse_post_event_allowed_on_groups = editor_group.id.to_s

    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour

    post =
      PostCreator.create!(
        event_author,
        title: "Author topic-create permission lost",
        category: restricted_category.id,
        raw: "Original wiki meeting notes.",
      )

    expect(PostRevisor.new(post).revise!(event_author, { wiki: true }, bypass_bump: true)).to eq(
      true,
    )

    recurring_raw = <<~RAW
      [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
      Recurrence added by the authorised wiki editor.
      [/event]
    RAW

    expect(PostRevisor.new(post).revise!(editor, { raw: recurring_raw }, bypass_bump: true)).to eq(
      true,
    )

    post.reload
    event_date = post.event.event_dates.pending.first

    # The editor never had topic-create permission. That did not invalidate
    # the authorised recurrence edit. Now remove topic-create permission from
    # the displayed author as well while retaining category visibility/replying.
    restricted_category.set_permissions(
      author_group.name => :create_post,
      editor_group.name => :create_post,
    )
    restricted_category.save!

    expect(event_author.guardian.can_see?(post.topic.reload)).to eq(true)
    expect(event_author.guardian.can_create_topic_on_category?(restricted_category)).to eq(false)
    expect(editor.guardian.can_create_topic_on_category?(restricted_category)).to eq(false)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to fail_a_policy(:rollover_allowed)
    end.not_to change(Topic, :count)

    expect(event_date.reload.finished_at).to be_nil
  end

  it "refuses rollover when the original author can no longer see the source topic" do
    event_author = Fabricate(:user, refresh_auto_groups: true)
    event_creators = Fabricate(:group, users: [event_author])
    SiteSetting.discourse_post_event_allowed_on_groups = event_creators.id.to_s

    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Read-restricted author rollover"

    post = PostCreator.create!(event_author, title:, category: category.id, raw: <<~RAW)
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
          Meeting notes.
          [/event]
        RAW

    event_date = post.reload.event.event_dates.pending.first

    restricted_category = Fabricate(:private_category, group: Fabricate(:group))
    post.topic.update!(category: restricted_category)

    expect(event_author.guardian.can_see?(post.topic.reload)).to eq(false)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to fail_a_policy(:rollover_allowed)
    end.not_to change(Topic, :count)

    expect(event_date.reload.finished_at).to be_nil
  end

  it "refuses to publish a shared draft as an ordinary successor topic" do
    shared_drafts_category = Fabricate(:category)
    destination_category = Fabricate(:category)

    SiteSetting.shared_drafts_category = shared_drafts_category.id
    SiteSetting.shared_drafts_allowed_groups = Group::AUTO_GROUPS[:admins].to_s

    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour

    post =
      PostCreator.create!(
        author,
        title: "Shared draft recurring event",
        category: shared_drafts_category.id,
        raw: <<~RAW,
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
          Draft meeting notes that must not be published automatically.
          [/event]
        RAW
      )

    Fabricate(:shared_draft, topic: post.topic, category: destination_category)

    source_topic = post.topic.reload
    event_date = post.reload.event.event_dates.pending.first

    expect(source_topic).to be_shared_draft
    expect(author.guardian.can_see?(source_topic)).to eq(true)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to fail_a_policy(:rollover_allowed)
    end.not_to change(Topic, :count)

    expect(event_date.reload.finished_at).to be_nil
  end

  it "does not carry recurring invitees who cannot see the successor topic" do
    event_author = Fabricate(:user, refresh_auto_groups: true)
    attendee = Fabricate(:user, refresh_auto_groups: true)
    event_creators = Fabricate(:group, users: [event_author])
    SiteSetting.discourse_post_event_allowed_on_groups = event_creators.id.to_s

    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Read-restricted attendee rollover"

    post = PostCreator.create!(event_author, title:, category: category.id, raw: <<~RAW)
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
          Meeting notes.
          [/event]
        RAW

    source_event = post.reload.event
    source_event.create_invitees(
      [
        {
          user_id: attendee.id,
          status: DiscourseEvents::Events::Invitee.statuses[:going],
          recurring: true,
          notified: true,
        },
      ],
    )
    event_date = source_event.event_dates.pending.first

    allowed_group = Fabricate(:group, users: [event_author])
    restricted_category = Fabricate(:private_category, group: allowed_group)
    post.topic.update!(category: restricted_category)

    source_topic = post.topic.reload
    expect(event_author.guardian.can_see?(source_topic)).to eq(true)
    expect(attendee.guardian.can_see?(source_topic)).to eq(false)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: source_topic.id).sole
    successor_event = successor.first_post.reload.event

    expect(
      DiscourseEvents::Events::Invitee.unscoped.exists?(
        post_id: successor_event.id,
        user_id: attendee.id,
      ),
    ).to eq(false)

    expect(TopicUser.exists?(topic_id: successor.id, user_id: attendee.id)).to eq(false)
  end

  it "uses a grace-period editor as the rendering principal for the next rollover" do
    freeze_time Time.utc(2027, 1, 1, 12)

    event_author = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
    staff_editor = Fabricate(:admin, refresh_auto_groups: true)
    event_creators = Fabricate(:group, users: [event_author])

    SiteSetting.discourse_post_event_allowed_on_groups = event_creators.id.to_s

    starts_at = Time.utc(2027, 1, 2, 12)
    ends_at = starts_at + 1.hour
    title = "Grace-period rendering principal"

    post = PostCreator.create!(event_author, title:, category: category.id, raw: <<~RAW)
          [event start="2027-01-02 12:00" end="2027-01-02 13:00" status="public" timezone="UTC" recurrence="every_week"]
          Original meeting notes.
          [/event]
        RAW

    staff_raw = post.raw.sub("Original meeting notes.", "Staff-corrected meeting notes.")

    expect(
      PostRevisor.new(post).revise!(staff_editor, { raw: staff_raw }, bypass_bump: true),
    ).to eq(true)

    post.reload
    expect(post.rendering_user_id).to eq(staff_editor.id)

    first_date = post.event.event_dates.pending.first
    freeze_time(ends_at + 1.hour)

    expect do
      expect(described_class.call(params: { event_date_id: first_date.id })).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole.first_post.reload

    expect(successor.rendering_user_id).to eq(staff_editor.id)
    expect(
      successor.topic.custom_fields[described_class::RENDERING_USER_ID_TOPIC_CUSTOM_FIELD].to_i,
    ).to eq(staff_editor.id)

    revision_count = successor.post_revisions.count

    author_raw =
      successor.raw.sub("Staff-corrected meeting notes.", "Author-corrected meeting notes.")

    expect(
      PostRevisor.new(successor).revise!(
        event_author,
        { raw: author_raw },
        revised_at: successor.last_version_at + 1.second,
        bypass_bump: true,
      ),
    ).to eq(true)

    successor.reload

    # This edit is deliberately inside the grace period, so it updates the
    # persisted rendering principal without creating a PostRevision.
    expect(successor.post_revisions.count).to eq(revision_count)
    expect(successor.rendering_user_id).to eq(event_author.id)

    # The inherited topic field is deliberately stale at this point.
    expect(
      successor.topic.reload.custom_fields[
        described_class::RENDERING_USER_ID_TOPIC_CUSTOM_FIELD
      ].to_i,
    ).to eq(staff_editor.id)

    second_date = successor.event.event_dates.pending.first
    freeze_time(second_date.ends_at + 1.hour)

    first_successor_topic_id = successor.topic_id

    expect do
      expect(described_class.call(params: { event_date_id: second_date.id })).to run_successfully
    end.to change(Topic, :count).by(1)

    next_successor =
      Topic
        .where(title:)
        .where.not(id: [post.topic_id, first_successor_topic_id])
        .sole
        .first_post
        .reload

    expect(next_successor.rendering_user_id).to eq(event_author.id)
    expect(
      next_successor.topic.custom_fields[
        described_class::RENDERING_USER_ID_TOPIC_CUSTOM_FIELD
      ].to_i,
    ).to eq(event_author.id)
  end

  it "does not render rollover content with broader privileges than the current raw editor" do
    editor = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
    profile_user = Fabricate(:user, trust_level: TrustLevel[1])

    profile_user.user_stat.update!(post_count: 0)
    profile_user.user_profile.update!(
      bio_raw: "private delegated rollover biography",
      location: "private delegated rollover location",
      website: "https://private-delegated-rollover.example.com",
    )

    SiteSetting.hide_new_user_profiles = true
    SiteSetting.edit_wiki_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
    SiteSetting.discourse_post_event_allowed_on_groups = Group::AUTO_GROUPS[:trust_level_0].to_s

    expect(author.admin?).to eq(true)
    expect(author.guardian.can_see_profile?(profile_user)).to eq(true)
    expect(editor.guardian.can_see_profile?(profile_user)).to eq(false)

    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Delegated rendering principal"
    profile_url = "#{Discourse.base_url}/u/#{profile_user.username}"

    Jobs.run_immediately!

    # Profile oneboxes contain an avatar. Avoid an unrelated HTTP image-size
    # lookup while retaining the real onebox rendering and permission checks.
    allow(RemoteImage).to receive(:size_and_animated).and_return([[288, 288], false])

    post =
      PostCreator.create!(
        author,
        title:,
        category: category.id,
        raw: "Original administrator-authored wiki notes.",
      )

    expect(PostRevisor.new(post).revise!(author, { wiki: true }, bypass_bump: true)).to eq(true)

    edited_raw = <<~RAW
      [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
      Event added by the wiki editor.
      [/event]

      #{profile_url}
    RAW

    expect(PostRevisor.new(post).revise!(editor, { raw: edited_raw }, bypass_bump: true)).to eq(
      true,
    )

    post.reload

    expect(post.user_id).to eq(author.id)
    expect(post.last_editor_id).to eq(editor.id)
    expect(post.cooked).not_to include(profile_user.user_profile.bio_raw)

    mechanical_raw = "#{post.raw}\n\nMechanical system rewrite."

    expect(
      PostRevisor.new(post).revise!(
        Discourse.system_user,
        { raw: mechanical_raw },
        bypass_bump: true,
      ),
    ).to eq(true)

    post.reload

    expect(post.last_editor_id).to eq(Discourse::SYSTEM_USER_ID)
    expect(post.rendering_user_id).to eq(editor.id)
    expect(post.cooked).not_to include(profile_user.user_profile.location)
    expect(post.cooked).not_to include(profile_user.user_profile.website)

    event_date = post.event.event_dates.pending.first
    original_topic_id = post.topic_id

    Oneboxer.invalidate(profile_url)
    allow(Oneboxer).to receive(:onebox).and_call_original

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    archived_post = post.reload
    successor_post = Topic.where(title:).where.not(id: original_topic_id).sole.first_post.reload

    expect(
      successor_post.topic.custom_fields[
        described_class::RENDERING_USER_ID_TOPIC_CUSTOM_FIELD
      ].to_i,
    ).to eq(editor.id)

    [archived_post, successor_post].each do |rendered_post|
      expect(rendered_post.raw).to include(profile_url)
      expect(rendered_post.cooked).not_to include(profile_user.user_profile.bio_raw)
      expect(rendered_post.cooked).not_to include(profile_user.user_profile.location)
      expect(rendered_post.cooked).not_to include(profile_user.user_profile.website)
    end

    # A later rebake starts from a freshly loaded Post, so the rendering
    # principal must be persisted rather than surviving only on the rollover
    # instance or in the ProcessPost arguments.
    aggregate_failures "rebaked rollover posts retain the editor's rendering permissions" do
      [archived_post, successor_post].each do |rendered_post|
        Oneboxer.invalidate(profile_url)

        reloaded_post = Post.find(rendered_post.id)
        reloaded_post.rebake!(invalidate_oneboxes: true)
        rebaked_post = Post.find(rendered_post.id)

        expect(rebaked_post.cooked).not_to include(profile_user.user_profile.bio_raw)
        expect(rebaked_post.cooked).not_to include(profile_user.user_profile.location)
        expect(rebaked_post.cooked).not_to include(profile_user.user_profile.website)
        expect(rebaked_post.rendering_user_id).to eq(editor.id)
      end
    end

    # The rendering principal must survive into the successor so a later
    # rollover does not fall back to the more privileged displayed author.
    second_event_date = successor_post.event.event_dates.pending.first
    first_successor_topic_id = successor_post.topic_id

    Oneboxer.invalidate(profile_url)

    expect do
      result = described_class.call(params: { event_date_id: second_event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    second_successor_post =
      Topic
        .where(title:)
        .where.not(id: [original_topic_id, first_successor_topic_id])
        .sole
        .first_post
        .reload

    expect(
      second_successor_post.topic.custom_fields[
        described_class::RENDERING_USER_ID_TOPIC_CUSTOM_FIELD
      ].to_i,
    ).to eq(editor.id)

    expect(second_successor_post.raw).to include(profile_url)
    expect(second_successor_post.cooked).not_to include(profile_user.user_profile.bio_raw)
    expect(second_successor_post.cooked).not_to include(profile_user.user_profile.location)
    expect(second_successor_post.cooked).not_to include(profile_user.user_profile.website)

    expect(Oneboxer).not_to have_received(:onebox).with(
      profile_url,
      hash_including(user_id: author.id),
    )
  end

  it "archives initial-capital Event recurrence aliases as a one-off" do
    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    until_at = starts_at + 4.weeks
    title = "Mixed-case recurrence rollover"
    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" Recurrence="every_week" RecurrenceUntil="#{until_at.utc.strftime("%Y-%m-%d %H:%M")}"]
          Meeting notes.
          [/event]
        RAW
    event_date = post.reload.event.event_dates.pending.first

    expect(post.event.recurrence).to eq("every_week")

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    archived = post.reload
    expect(archived.raw).not_to match(/\bRecurrence(?:Until)?=/)
    expect(archived.event.reload.recurrence).to be_nil
    expect(archived.event.recurrence_until).to be_nil

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    expect(successor.first_post.reload.event.recurrence).to eq("every_week")
  end

  it "rejects a stale archival revision and retries with updated content" do
    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Concurrent edit rollover"

    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
      [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
      Meeting notes.
      [/event]
    RAW

    event_date = post.reload.event.event_dates.pending.first
    original_raw = post.raw
    edited_raw = "#{original_raw}\n\nA user edit made before retry."
    force_stale_snapshot = true

    allow_any_instance_of(PostRevisor).to receive(:revise!).and_wrap_original do |method, *args|
      options = args.fetch(2)

      expected = force_stale_snapshot ? original_raw : edited_raw
      expect(options.fetch(:expected_raw)).to eq(expected)

      if force_stale_snapshot
        force_stale_snapshot = false
        args[2] = options.merge(expected_raw: "stale snapshot")
      end

      method.call(*args)
    end

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result.success?).to eq(false)
      expect(result["result.try.default"]&.exception).to be_a(ActiveRecord::RecordNotSaved)
    end.not_to change(Topic, :count)

    expect(force_stale_snapshot).to eq(false)
    expect(post.reload.raw).to eq(original_raw)
    expect(post.topic.reload.title).to eq(title)
    expect(event_date.reload.finished_at).to be_nil

    # A subsequent user edit is available when the rollover is retried.
    post.update_columns(raw: edited_raw)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    expect(successor.first_post.raw).to include("A user edit made before retry.")
  end

  it "does not retry an archival revision that fails for another reason" do
    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Archive validation failure"
    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
          Meeting notes.
          [/event]
        RAW
    event_date = post.reload.event.event_dates.pending.first
    original_raw = post.raw
    attempts = 0

    allow_any_instance_of(PostRevisor).to receive(:revise!) do |_revisor, *_args|
      attempts += 1
      false
    end

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result.success?).to eq(false)
      expect(result["result.try.default"]&.exception).to be_a(ActiveRecord::RecordNotSaved)
    end.not_to change(Topic, :count)

    expect(attempts).to eq(1)
    expect(post.reload.raw).to eq(original_raw)
    expect(event_date.reload.finished_at).to be_nil
  end

  it "creates a successor when a fenced quoted decoy precedes the Event" do
    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Fenced decoy recurring event"

    raw = <<~RAW
      ```
      [example text="
      ```

      [event start='#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}' end='#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}' status='public' timezone='UTC' recurrence='every_week']
      Meeting notes.
      [/event]

      "]: ordinary text
    RAW

    post = PostCreator.create!(author, title:, category: category.id, raw:)
    event_date = post.reload.event.event_dates.pending.first

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    archived = post.reload.raw
    expect(archived).to include('[example text="')
    expect(archived).not_to include("recurrence='every_week'")

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    expect(successor.first_post.reload.event.recurrence).to eq("every_week")
  end

  it "archives the occurrence and creates a successor" do
    starts_at = 7.days.after.change(sec: 0)
    ends_at = starts_at + 1.hour
    title = "Service-object rollover"
    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_week"]
          Meeting notes.
          [/event]
        RAW
    event_date = post.reload.event.event_dates.pending.first

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    expect(successor.first_post.reload.event.recurrence).to eq("every_week")
    expect(post.reload.raw).not_to include('recurrence="every_week"')
    expect(post.last_editor_id).to eq(author.id)
  end

  it "allows a near-limit first occurrence to archive when the archival rewrite grows" do
    freeze_time Time.utc(2027, 1, 1, 12)

    SiteSetting.max_post_length = 600

    host = Fabricate(:user, username: "oldhost")

    starts_at = Time.utc(2027, 1, 2, 12)
    ends_at = starts_at + 1.hour
    title = "Near-limit growing archive"

    opening =
      %([event start="2027-01-02 12:00" end="2027-01-02 13:00" status="public" timezone="UTC" recurrence="every_week" hosts="#{host.username}"])
    closing = "[/event]"

    notes_length = SiteSetting.max_post_length - opening.length - closing.length - 2
    expect(notes_length).to be_positive

    notes = "N" * notes_length
    raw = "#{opening}\n#{notes}\n#{closing}"

    expect(raw.length).to eq(SiteSetting.max_post_length)

    post = PostCreator.create!(author, title:, category: category.id, raw:)
    event_date = post.reload.event.event_dates.pending.first

    # Archival resolves persisted host identities to their current usernames.
    # Together with offset-bearing timestamp serialization, this makes the
    # automated archived raw longer than the valid source raw.
    host.update!(username: "abcdefghijklmnopqrst")

    post.reload
    expect(post.event.hosts.map(&:username)).to contain_exactly(host.username)

    freeze_time(ends_at + 1.hour)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    archived = post.reload

    expect(archived.raw.length).to be > SiteSetting.max_post_length
    expect(archived.raw).to include(notes)
    expect(archived.raw).to match(/hosts="?#{Regexp.escape(host.username)}"?/)
    expect(archived.event.recurrence).to be_nil

    successor = Topic.where(title:).where.not(id: post.topic_id).sole.first_post.reload

    expect(successor.raw).to include(notes)
    expect(successor.event.recurrence).to eq("every_week")
  end

  it "preserves a valid near-limit post when creating its successor" do
    freeze_time Time.utc(2027, 1, 1, 12)

    SiteSetting.max_post_length = 600

    starts_at = Time.utc(2027, 1, 2, 12)
    ends_at = starts_at + 1.hour
    title = "Near-limit recurring event"

    opening =
      '[event start="2027-01-02 12:00" end="2027-01-02 13:00" status="public" timezone="UTC" recurrence="every_week"]'
    closing = "[/event]"

    notes_length = SiteSetting.max_post_length - opening.length - closing.length - 2
    expect(notes_length).to be_positive

    notes = "N" * notes_length
    raw = "#{opening}\n#{notes}\n#{closing}"

    expect(raw.length).to eq(SiteSetting.max_post_length)

    post = PostCreator.create!(author, title:, category: category.id, raw:)
    event_date = post.reload.event.event_dates.pending.first

    freeze_time(ends_at + 1.hour)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    successor_post = successor.first_post.reload

    expect(successor_post.raw).to include(notes)
    expect(successor_post.event.recurrence).to eq("every_week")

    second_date = successor_post.event.event_dates.pending.first
    freeze_time(second_date.ends_at + 1.hour)

    expect do
      result = described_class.call(params: { event_date_id: second_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    archived_successor = successor_post.reload

    expect(archived_successor.raw).to include(notes)
    expect(archived_successor.event.recurrence).to be_nil

    next_successor =
      Topic.where(title:).where.not(id: [post.topic_id, successor.id]).sole.first_post.reload

    expect(next_successor.raw).to include(notes)
    expect(next_successor.event.recurrence).to eq("every_week")
  end

  it "links consecutive successor topics without accumulating continuation links" do
    freeze_time Time.utc(2027, 1, 1, 12)

    starts_at = Time.utc(2027, 1, 2, 12)
    ends_at = starts_at + 1.hour
    title = "Linked weekly occurrence"

    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
      [event start="2027-01-02 12:00" end="2027-01-02 13:00" status="public" timezone="UTC" recurrence="every_week"]
      Original meeting notes.
      [/event]
    RAW

    original_topic = post.topic
    first_date = post.reload.event.event_dates.pending.first

    freeze_time(ends_at + 1.hour)

    expect do
      expect(described_class.call(params: { event_date_id: first_date.id })).to run_successfully
    end.to change(Topic, :count).by(1)

    second_topic = Topic.where(title:).where.not(id: original_topic.id).sole
    second_post = second_topic.first_post.reload

    original_url = post.reload.full_url
    first_link = "[#{original_topic.reload.markdown_link_title}](#{original_url})"
    first_prefix = "#{I18n.t("js.post.continue_discussion", postLink: first_link)}\n\n"

    expect(first_prefix).to start_with("Continuing the discussion from ")
    expect(second_post.raw).to include("\n\n[event")
    expect(second_post.raw).to start_with(first_prefix)
    expect(second_post.raw).to include("Original meeting notes.")
    expect(second_post.event.recurrence).to eq("every_week")

    expect(
      TopicLink.exists?(
        topic_id: second_topic.id,
        link_topic_id: original_topic.id,
        reflection: false,
      ),
    ).to eq(true)

    expect(
      TopicLink.exists?(
        topic_id: original_topic.id,
        link_topic_id: second_topic.id,
        reflection: true,
      ),
    ).to eq(true)

    second_date = second_post.event.event_dates.pending.first
    freeze_time(second_date.ends_at + 1.hour)

    expect do
      expect(described_class.call(params: { event_date_id: second_date.id })).to run_successfully
    end.to change(Topic, :count).by(1)

    third_topic = Topic.where(title:).where.not(id: [original_topic.id, second_topic.id]).sole
    third_post = third_topic.first_post.reload

    second_link = "[#{second_topic.reload.markdown_link_title}](#{second_post.reload.full_url})"
    second_prefix = "#{I18n.t("js.post.continue_discussion", postLink: second_link)}\n\n"

    expect(third_post.raw).to start_with(second_prefix)
    expect(third_post.raw).not_to include(first_prefix)
    expect(third_post.raw).not_to include(original_url)
    expect(third_post.raw).to include("Original meeting notes.")
    expect(third_post.event.recurrence).to eq("every_week")

    expect(second_post.reload.raw).to start_with(first_prefix)

    expect(
      TopicLink.exists?(
        topic_id: third_topic.id,
        link_topic_id: second_topic.id,
        reflection: false,
      ),
    ).to eq(true)

    expect(
      TopicLink.exists?(topic_id: second_topic.id, link_topic_id: third_topic.id, reflection: true),
    ).to eq(true)
  end

  it "skips missed occurrences when a rollover runs late" do
    freeze_time Time.utc(2026, 10, 1, 12)

    starts_at = Time.utc(2026, 10, 2, 12)
    ends_at = starts_at + 1.hour
    title = "Delayed weekly rollover"

    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
      [event start="2026-10-02 12:00" end="2026-10-02 13:00" status="public" timezone="UTC" recurrence="every_week"]
      Weekly meeting.
      [/event]
    RAW
    event_date = post.reload.event.event_dates.pending.first

    # October 9 and 16 have passed. The next occurrence is October 23.
    freeze_time Time.utc(2026, 10, 20, 12)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    expect(successor.first_post.reload.event.original_starts_at).to eq_time(
      Time.utc(2026, 10, 23, 12),
    )
    expect(post.reload.event.recurrence).to be_nil
  end

  it "archives the final occurrence without a successor when the series has ended" do
    freeze_time Time.utc(2026, 10, 1, 12)

    title = "Expired weekly rollover"
    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
      [event start="2026-10-02 12:00" end="2026-10-02 13:00" status="public" timezone="UTC" recurrence="every_week" recurrence-until="2026-10-16 12:00"]
      Weekly meeting.
      [/event]
    RAW
    event_date = post.reload.event.event_dates.pending.first

    # The final scheduled occurrence has already passed.
    freeze_time Time.utc(2026, 10, 24, 12)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.not_to change(Topic, :count)

    expect(post.reload.event.recurrence).to be_nil
    expect(post.raw).not_to include('recurrence="every_week"')
    expect(post.raw).not_to include("recurrence-until=")
  end

  it "preserves distinct UTC offsets when archiving a DST fall-back occurrence" do
    freeze_time Time.utc(2026, 10, 30, 12)

    starts_at = Time.iso8601("2026-11-01T01:30:00-04:00")
    ends_at = Time.iso8601("2026-11-01T01:30:00-05:00")
    title = "DST fall-back rollover"

    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
      [event start="2026-11-01 01:30:00 -04:00" end="2026-11-01 01:30:00 -05:00" status="public" timezone="America/New_York" recurrence="every_week"]
      Meeting across the repeated hour.
      [/event]
    RAW

    event_date = post.reload.event.event_dates.pending.first
    expect(event_date.starts_at).to eq_time(starts_at)
    expect(event_date.ends_at).to eq_time(ends_at)

    freeze_time(ends_at + 1.hour)

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    archived = post.reload
    expect(archived.raw).to include('start="2026-11-01 01:30:00 -04:00"')
    expect(archived.raw).to include('end="2026-11-01 01:30:00 -05:00"')
    expect(archived.event.reload.original_starts_at).to eq_time(starts_at)
    expect(archived.event.original_ends_at).to eq_time(ends_at)
    # The scheduled monitor, not this service, marks the occurrence finished.
    expect(event_date.reload.finished_at).to be_nil

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    expect(successor.first_post.reload.event.recurrence).to eq("every_week")
  end

  it "preserves the original last-Monday rule when listing successor occurrences" do
    freeze_time Time.utc(2026, 8, 1, 12)

    starts_at = Time.utc(2026, 8, 31, 12)
    ends_at = starts_at + 1.hour
    title = "Monthly last-Monday rollover"

    post = PostCreator.create!(author, title:, category: category.id, raw: <<~RAW)
          [event start="#{starts_at.utc.strftime("%Y-%m-%d %H:%M")}" end="#{ends_at.utc.strftime("%Y-%m-%d %H:%M")}" status="public" timezone="UTC" recurrence="every_month"]
          Monthly meeting notes.
          [/event]
        RAW

    event_date = post.reload.event.event_dates.pending.first

    expect do
      result = described_class.call(params: { event_date_id: event_date.id })
      expect(result).to run_successfully
    end.to change(Topic, :count).by(1)

    successor = Topic.where(title:).where.not(id: post.topic_id).sole
    successor_event = successor.first_post.reload.event

    # September's last Monday is its fourth Monday, but the original
    # August anchor was the fifth Monday (meaning the last Monday).
    expect(successor_event.original_starts_at).to eq_time(Time.utc(2026, 9, 28, 12))
    expect(successor_event.recurrence_anchor_starts_at).to eq_time(starts_at)

    occurrences =
      successor_event.recurring_occurrences(
        after: successor_event.original_starts_at + 1.second,
        limit: 3,
      )

    expect(occurrences.map { |occurrence| occurrence[:starts_at] }).to eq(
      [Time.utc(2026, 10, 26, 12), Time.utc(2026, 11, 30, 12), Time.utc(2026, 12, 28, 12)],
    )
  end
end
