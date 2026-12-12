# frozen_string_literal: true

class Draft < ActiveRecord::Base
  NEW_TOPIC = "new_topic"
  NEW_PRIVATE_MESSAGE = "new_private_message"
  PRIVATE_MESSAGE_ACTION = "privateMessage"
  EXISTING_TOPIC = "topic_"
  TOPIC_KEY = /\Atopic_(\d+)(?:_|\z)/
  FORUM_TOPIC_PROOF = "_forum_topic_proof"

  belongs_to :user

  has_many :upload_references, as: :target, dependent: :delete_all

  validates :draft_key, length: { maximum: 40 }

  after_commit :update_draft_count, on: %i[create destroy]

  class OutOfSequence < StandardError
  end

  PrivateMessageNotAllowed = Class.new(Discourse::InvalidAccess)
  TopicNotFound = Class.new(StandardError)
  LimitExceeded = Class.new(StandardError)
  ContentTooLong = Class.new(StandardError)
  ReadResult = Data.define(:sequence, :data)

  def self.read(
    guardian:,
    key:,
    sequence: nil,
    include_private_messages: false,
    requester_only: false
  )
    raise Discourse::InvalidAccess unless guardian.authenticated?
    raise Discourse::InvalidParameters unless key.is_a?(String) && key.length.between?(1, 40)

    if !sequence.nil?
      sequence = Discourse::Utils.exact_integer(sequence)
      raise Discourse::InvalidParameters unless sequence && sequence >= 0
    end

    if !include_private_messages && key.start_with?(NEW_PRIVATE_MESSAGE)
      raise PrivateMessageNotAllowed
    end

    user = guardian.user
    topic_scope =
      visible_topic_scope_for_key(key, guardian:, deleted: requester_only ? :visible : :include)
    if topic_scope
      archetype = topic_scope.pick(:archetype)
      if archetype == Archetype.private_message
        if (requester_only || !include_private_messages) &&
             !topic_scope.private_messages_for_user(user).exists?
          archetype = nil
        elsif !include_private_messages
          raise PrivateMessageNotAllowed
        end
      end
    end

    sequence ||= DraftSequence.current(user, key)
    draft = get(user, key, sequence, include_topic_proof: true)
    return if draft.blank?
    data =
      begin
        JSON.parse(draft)
      rescue JSON::ParserError
        {}
      end
    data = {} if !data.is_a?(Hash)
    return if topic_scope && archetype.nil? && !owned_forum_draft?(key, user, data)
    if !include_private_messages &&
         (
           data["action"] == PRIVATE_MESSAGE_ACTION ||
             data["archetypeId"] == Archetype.private_message
         )
      raise PrivateMessageNotAllowed
    end

    data.delete(FORUM_TOPIC_PROOF)
    ReadResult.new(sequence:, data:)
  end

  def self.visible_topic_scope_for_key(key, guardian:, deleted: :include)
    topic_id = topic_id_for_key(key)
    return unless topic_id

    guardian.visible_topic_scope(Topic.with_deleted.where(id: topic_id), deleted:)
  end

  def self.topic_id_for_key(key)
    key[TOPIC_KEY, 1]&.to_i
  end
  private_class_method :topic_id_for_key

  def self.private_message_draft?(key, guardian:, existing:, data:, deleting:)
    if key.start_with?(NEW_PRIVATE_MESSAGE) || data["action"] == PRIVATE_MESSAGE_ACTION ||
         data["archetypeId"] == Archetype.private_message
      return true
    end

    scope = visible_topic_scope_for_key(key, guardian:)
    return unless scope

    topic_archetype = scope.pick(:archetype)
    if existing && topic_archetype.nil?
      return !owned_forum_draft?(key, guardian.user, data, deleting:)
    end

    topic_archetype == Archetype.private_message
  end
  private_class_method :private_message_draft?

  def self.owned_forum_draft?(key, user, data, deleting: false)
    topic_id = topic_id_for_key(key)
    return false unless topic_id

    topics = Topic.with_deleted.where(id: topic_id)
    proof = data[FORUM_TOPIC_PROOF] if data.is_a?(Hash)
    if proof.is_a?(String) && forum_topic_verifier.verified(proof) == forum_topic_claim(user, key)
      return topics.listable_topics.exists? || (deleting && !topics.exists?)
    end

    viewed = TopicViewItem.where(user_id: user.id, topic_id:).select(:topic_id)
    topics.listable_topics.exists?(id: viewed)
  end
  private_class_method :owned_forum_draft?

  def self.forum_topic_verifier
    Rails.application.message_verifier(:draft_forum_topic)
  end
  private_class_method :forum_topic_verifier

  def self.forum_topic_claim(user, key)
    [RailsMultisite::ConnectionManagement.current_db, user.id, key]
  end
  private_class_method :forum_topic_claim

  def self.write(
    guardian:,
    key:,
    reply:,
    title: nil,
    category_id: nil,
    tags: nil,
    action: nil,
    sequence: 0,
    include_private_messages: false,
    requester_only: false
  )
    user = guardian.user or raise Discourse::InvalidAccess
    sequence = write_sequence!(key, sequence)
    archetype = writable_topic_archetype!(key, guardian:, requester_only:)

    action ||= default_write_action(key)
    data = { reply:, action:, title:, categoryId: category_id }.compact
    data[:tags] = tags if tags.present?
    data[:archetypeId] = archetype if archetype == Archetype.private_message
    data[:topic_id] = topic_id_for_key(key) if archetype
    serialized = data.to_json
    raise ContentTooLong if serialized.length > SiteSetting.max_draft_length

    if archetype && archetype != Archetype.private_message
      serialized =
        data.merge(
          FORUM_TOPIC_PROOF => forum_topic_verifier.generate(forum_topic_claim(user, key)),
        ).to_json
    end
    set(user, key, sequence, serialized) do |existing|
      ensure_draft_write_access!(key, guardian:, existing:, action:, include_private_messages:)
    end
  end

  def self.delete_for_user(
    guardian:,
    key:,
    sequence:,
    include_private_messages: false,
    requester_only: false
  )
    user = guardian.user or raise Discourse::InvalidAccess
    sequence = write_sequence!(key, sequence)
    clear(user, key, sequence) do |existing|
      if requester_only &&
           !(existing && owned_forum_draft?(key, user, existing.parsed_data, deleting: true))
        writable_topic_archetype!(key, guardian:, requester_only:)
      end
      ensure_draft_write_access!(
        key,
        guardian:,
        existing:,
        include_private_messages:,
        deleting: true,
      )
    end
  end

  def self.writable_topic_archetype!(key, guardian:, requester_only:)
    scope = visible_topic_scope_for_key(key, guardian:)
    return unless scope

    if requester_only
      scope = scope.where(deleted_at: nil)
      scope =
        scope
          .where.not(archetype: Archetype.private_message)
          .or(scope.private_messages_for_user(guardian.user))
    end
    scope.pick(:archetype) or raise TopicNotFound
  end
  private_class_method :writable_topic_archetype!

  def self.write_sequence!(key, sequence)
    sequence = Discourse::Utils.exact_integer(sequence)
    unless key.is_a?(String) && key.length.between?(1, 40) && sequence && sequence >= 0
      raise Discourse::InvalidParameters
    end
    sequence
  end
  private_class_method :write_sequence!

  def self.ensure_draft_write_access!(
    key,
    guardian:,
    existing:,
    include_private_messages:,
    action: nil,
    deleting: false
  )
    return if include_private_messages

    data = existing&.parsed_data
    data = {} unless data.is_a?(Hash)
    if action == PRIVATE_MESSAGE_ACTION ||
         private_message_draft?(key, guardian:, existing:, data:, deleting:)
      raise PrivateMessageNotAllowed
    end
  end
  private_class_method :ensure_draft_write_access!

  def self.default_write_action(key)
    return "createTopic" if key == NEW_TOPIC
    return PRIVATE_MESSAGE_ACTION if key == NEW_PRIVATE_MESSAGE
    "reply" if key.match?(/\Atopic_\d+\z/)
  end
  private_class_method :default_write_action

  def self.set(user, key, sequence, data, owner = nil, force_save: false, guardian: nil)
    return 0 if !User.human_user_id?(user.id)
    force_save = force_save.to_s == "true"
    drafts = where(user_id: user.id, draft_key: key)
    observed_draft_id = drafts.pick(:id)

    if guardian && visible_topic_scope_for_key(key, guardian:)&.listable_topics&.exists?
      draft = JSON.parse(data)
      if draft.is_a?(Hash)
        draft[FORUM_TOPIC_PROOF] = forum_topic_verifier.generate(forum_topic_claim(user, key))
        data = draft.to_json
      end
    end

    if SiteSetting.backup_drafts_to_pm_length > 0 &&
         SiteSetting.backup_drafts_to_pm_length < data.length
      yield drafts.find_by(id: observed_draft_id) if block_given?
      ensure_capacity_for_new_draft!(user.id) unless observed_draft_id
      backup_draft(user, key, sequence, data)
    end

    created = false
    with_save_lock(user.id, key, creating: !observed_draft_id) do |current|
      draft_id, current_owner = drafts.pick(:id, :owner)
      yield(draft_id && drafts.find(draft_id)) if block_given?

      unless force_save && draft_id
        # the first save keeps its sequence, so also check if another save created the draft.
        raise Draft::OutOfSequence if draft_id != observed_draft_id || current.sequence != sequence
      end

      if !draft_id
        ensure_capacity_for_new_draft!(user.id)
        draft_id =
          DB.query_single(<<~SQL, user_id: user.id, draft_key: key, data:, sequence:, owner:).first
          INSERT INTO drafts (user_id, draft_key, data, sequence, owner, created_at, updated_at)
          VALUES (:user_id, :draft_key, :data, :sequence, :owner, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
          ON CONFLICT (user_id, draft_key) DO NOTHING
          RETURNING id
        SQL
        raise Draft::OutOfSequence unless draft_id
        created = true
      end

      # draft deletion removes references before locking the draft row.
      UploadReference.ensure_exist!(
        upload_ids: Upload.extract_upload_ids(data),
        target_type: "Draft",
        target_id: draft_id,
      )

      if !created
        sequence = current.sequence + 1
        current.update!(sequence:)
        updated = DB.exec(<<~SQL, id: draft_id, sequence:, data:, owner: owner || current_owner)
          UPDATE drafts
             SET sequence = :sequence
               , data = :data
               , revisions = revisions + 1
               , owner = :owner
               , updated_at = CURRENT_TIMESTAMP
           WHERE id = :id
        SQL
        raise Draft::OutOfSequence if updated.zero?
      end
    end

    UserStat.update_draft_count(user.id) if created
    sequence
  end

  def self.with_save_lock(user_id, key, creating:, &block)
    return DraftSequence.with_locked_sequence(user_id, key, &block) unless creating

    transaction(requires_new: true) do
      # a new key must reserve capacity before taking its individual sequence lock.
      DB.exec(
        "SELECT pg_advisory_xact_lock(hashtextextended(:key, 0))",
        key: "draft-create/#{user_id}",
      )
      DraftSequence.with_locked_sequence(user_id, key, &block)
    end
  end
  private_class_method :with_save_lock

  def self.ensure_capacity_for_new_draft!(user_id)
    raise LimitExceeded if where(user_id:).count >= SiteSetting.max_drafts_per_user
  end
  private_class_method :ensure_capacity_for_new_draft!

  def self.get(user, key, sequence, include_topic_proof: false)
    return if !user || !user.id || !User.human_user_id?(user.id)

    opts = { user_id: user.id, draft_key: key, sequence: sequence }

    current_sequence, data, draft_sequence = DB.query_single(<<~SQL, opts)
      WITH draft AS (
        SELECT data, sequence
        FROM drafts
        WHERE draft_key = :draft_key AND user_id = :user_id
      ),
      draft_sequence AS (
        SELECT sequence
        FROM draft_sequences
        WHERE draft_key = :draft_key AND user_id = :user_id
      )
      SELECT
        ( SELECT sequence FROM draft_sequence) ,
        ( SELECT data FROM draft ),
        ( SELECT sequence FROM draft )
    SQL

    current_sequence ||= 0

    raise Draft::OutOfSequence if sequence != current_sequence

    return if current_sequence != draft_sequence

    include_topic_proof ? data : without_topic_proof(data)
  end

  def self.without_topic_proof(data)
    return data if !data&.include?(FORUM_TOPIC_PROOF)

    draft = JSON.parse(data)
    return data if !draft.is_a?(Hash) || !draft.key?(FORUM_TOPIC_PROOF)

    draft.except(FORUM_TOPIC_PROOF).to_json
  rescue JSON::ParserError
    data
  end

  def self.clear(user, key, sequence)
    if !user || !user.id || !User.human_user_id?(user.id)
      raise StandardError.new("user not present")
    end

    drafts = where(user_id: user.id, draft_key: key)
    observed_draft_id = drafts.pick(:id)
    if !observed_draft_id
      yield nil if block_given?
      if sequence != DraftSequence.current(user, key)
        raise Draft::OutOfSequence.new("bad draft sequence")
      end
      return []
    end

    DraftSequence.with_locked_sequence(user.id, key) do |current|
      draft = drafts.take
      raise Draft::OutOfSequence.new("draft was replaced") if draft && draft.id != observed_draft_id
      yield draft if block_given?
      raise Draft::OutOfSequence.new("bad draft sequence") if sequence != current.sequence
      draft ? [draft.destroy] : []
    end
  end

  def display_user
    post&.user || topic&.user || user
  end

  def parsed_data
    JSON.parse(data)
  rescue JSON::ParserError
    {}
  end

  def topic_id
    draft_key.gsub(EXISTING_TOPIC, "").to_i if draft_key.starts_with?(EXISTING_TOPIC)
  end

  def topic_preloaded?
    !!defined?(@topic)
  end

  def topic
    topic_preloaded? ?
      @topic :
      @topic = Draft.allowed_draft_topics_for_user(user).find_by(id: topic_id)
  end

  def preload_topic(topic)
    @topic = topic
  end

  def post_id
    parsed_data["postId"]
  end

  def post_preloaded?
    !!defined?(@post)
  end

  def post
    post_preloaded? ? @post : @post = Draft.allowed_draft_posts_for_user(user).find_by(id: post_id)
  end

  def preload_post(post)
    @post = post
  end

  def self.preload_data(drafts, user)
    topic_ids = drafts.map(&:topic_id)
    post_ids = drafts.map(&:post_id)

    topics = allowed_draft_topics_for_user(user).where(id: topic_ids)
    posts = allowed_draft_posts_for_user(user).where(id: post_ids)

    drafts.each do |draft|
      draft.preload_topic(topics.detect { |t| t.id == draft.topic_id })
      draft.preload_post(posts.detect { |p| p.id == draft.post_id })
    end
  end

  def self.allowed_draft_topics_for_user(user)
    topics = Topic.listable_topics.secured(Guardian.new(user))
    pms = Topic.private_messages_for_user(user)
    topics.or(pms)
  end

  def self.allowed_draft_posts_for_user(user)
    # Drafts only preload PMs the user participates in, including for moderators.
    Post.secured(Guardian.new(user)).joins(:topic).merge(allowed_draft_topics_for_user(user))
  end

  def self.stream(opts = nil)
    opts ||= {}

    user_id = opts[:user].id
    offset = (opts[:offset] || 0).to_i
    limit = (opts[:limit] || 30).to_i

    stream =
      Draft
        .where(user_id: user_id)
        .where(<<~SQL)
          sequence >= COALESCE(
            (SELECT sequence FROM draft_sequences
             WHERE draft_sequences.user_id = drafts.user_id
             AND draft_sequences.draft_key = drafts.draft_key),
            0
          )
        SQL
        .order(updated_at: :desc, id: :desc)
        .offset(offset)
        .limit(limit)

    # Preload posts and topics to avoid N+1 queries
    Draft.preload_data(stream, opts[:user])

    stream
  end

  def self.cleanup!
    Draft.where(<<~SQL).in_batches(of: 100).destroy_all
      sequence < (
        SELECT MAX(s.sequence)
          FROM draft_sequences s
          WHERE s.draft_key = drafts.draft_key
          AND s.user_id = drafts.user_id
      )
    SQL

    # remove old drafts
    delete_drafts_older_than_n_days = SiteSetting.delete_drafts_older_than_n_days.days.ago
    Draft.where("updated_at < ?", delete_drafts_older_than_n_days).in_batches(of: 100).destroy_all

    UserStat.update_draft_count
  end

  def self.backup_draft(user, key, sequence, data)
    reply = JSON.parse(data)["reply"] || ""
    return if reply.length < SiteSetting.backup_drafts_to_pm_length

    post_id = BackupDraftPost.where(user_id: user.id, key: key).pick(:post_id)
    post = Post.where(id: post_id).first if post_id

    BackupDraftPost.where(user_id: user.id, key: key).delete_all if post_id && !post

    indented_reply = reply.split("\n").map! { |l| "    #{l}" }
    draft_body = <<~MD
      #{indented_reply.join("\n")}

      ```text
      seq: #{sequence}
      key: #{key}
      ```
    MD

    return if post && post.raw == draft_body

    if !post
      topic = ensure_draft_topic!(user)
      Post.transaction do
        post =
          PostCreator.new(
            user,
            raw: draft_body,
            skip_jobs: true,
            skip_validations: true,
            topic_id: topic.id,
          ).create
        BackupDraftPost.create!(user_id: user.id, key: key, post_id: post.id)
      end
    elsif post.last_version_at > 5.minutes.ago
      # bypass all validations here to maximize speed
      post.update_columns(
        raw: draft_body,
        cooked: PrettyText.cook(draft_body),
        updated_at: Time.zone.now,
      )
    else
      revisor = PostRevisor.new(post, post.topic)
      revisor.revise!(
        user,
        { raw: draft_body },
        bypass_bump: true,
        skip_validations: true,
        skip_staff_log: true,
        bypass_rate_limiter: true,
      )
    end
  rescue => e
    Discourse.warn_exception(e, message: "Failed to backup draft")
  end

  def self.ensure_draft_topic!(user)
    topic_id = BackupDraftTopic.where(user_id: user.id).pick(:topic_id)
    topic = Topic.find_by(id: topic_id) if topic_id

    BackupDraftTopic.where(user_id: user.id).delete_all if topic_id && !topic

    if !topic
      Topic.transaction do
        creator =
          PostCreator.new(
            user,
            title: I18n.t("draft_backup.pm_title"),
            archetype: Archetype.private_message,
            raw: I18n.t("draft_backup.pm_body"),
            skip_jobs: true,
            skip_validations: true,
            target_usernames: user.username,
          )
        topic = creator.create.topic
        BackupDraftTopic.create!(topic_id: topic.id, user_id: user.id)
      end
    end

    topic
  end

  def update_draft_count
    UserStat.update_draft_count(user_id)
  end
end

# == Schema Information
#
# Table name: drafts
#
#  id         :integer          not null, primary key
#  data       :text             not null
#  draft_key  :string           not null
#  owner      :string
#  revisions  :integer          default(1), not null
#  sequence   :bigint           default(0), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :integer          not null
#
# Indexes
#
#  index_drafts_on_user_id_and_draft_key  (user_id,draft_key) UNIQUE
#
