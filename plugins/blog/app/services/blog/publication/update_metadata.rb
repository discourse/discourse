# frozen_string_literal: true

class Blog::Publication::UpdateMetadata
  include Service::Base
  include Blog::DraftsCategoryStep
  include Blog::VisibleTopicStep

  params do
    attribute :topic_id, :integer
    attribute :metadata

    validates :topic_id, :metadata, presence: true

    def author_name = metadata.to_h.stringify_keys["author"].to_s.strip
  end

  model :topic
  policy :blog_ready, class_name: Blog::Policy::Ready
  step :ensure_drafts_category
  policy :can_edit_article
  policy :can_use_cover_upload
  model :author, optional: true
  policy :can_credit_author

  transaction do
    model :publication, :stage_metadata
    policy :can_edit_locked_article
    step :save_metadata
    step :log_metadata_change
  end

  private

  # Usernames and group names share one namespace, so a name is one or the other.
  # Inactive users count: the topic's owner may be one, and every save names the author.
  # Automatic groups, like trust levels, are not who wrote an article.
  def fetch_author(params:)
    name = params.author_name
    return if name.blank?
    User.human_users.find_by(username_lower: User.normalize_username(name)) ||
      Group.find_by(name:, automatic: false)
  end

  def stage_metadata(params:, topic:, author:)
    publication = Blog::Publication.lock_for_topic(topic)
    metadata = with_co_author_ids(params.metadata)
    publication.stage_metadata(with_author_ids(metadata, author, publication.editable_topic.user))
  end

  # The editor names the author by username or group name. Crediting the topic's owner
  # stores nothing, so the byline keeps following the topic.
  def with_author_ids(metadata, author, owner)
    return metadata if !metadata.key?("author")
    chosen = author if author != owner
    metadata.except("author").merge(
      "author_user_id" => (chosen.id if chosen.is_a?(User)),
      "author_group_id" => (chosen.id if chosen.is_a?(Group)),
    )
  end

  # The editor names co-authors by username. An unknown or inactive one becomes nil,
  # which the publication rejects.
  def with_co_author_ids(metadata)
    metadata = metadata.to_h.stringify_keys
    return metadata if !metadata.key?("co_authors")
    usernames = metadata.delete("co_authors").to_s.split(",").map { User.normalize_username(_1) }
    ids = User.where(active: true, username_lower: usernames).pluck(:username_lower, :id).to_h
    metadata.merge("co_author_ids" => ids.values_at(*usernames))
  end

  # Upload ids are guessable, so a new cover must be one the editor uploaded.
  # Identical files share one upload, so a re-upload only adds a UserUpload row.
  def can_use_cover_upload(params:, topic:, guardian:)
    upload_id = params.metadata.to_h.stringify_keys["cover_upload_id"].presence
    return true if upload_id.nil? || guardian.is_admin?
    current = Blog::Publication.for_topic(topic).editorial_metadata["cover_upload_id"]
    return true if upload_id.to_s == current.to_s

    user_id = guardian.user.id
    Upload.exists?(id: upload_id, user_id:) || UserUpload.exists?(upload_id:, user_id:)
  end

  # A newly credited group must be one the editor can see. The publication itself
  # accepts any id, so an author deleted later never blocks a save or a publish.
  def can_credit_author(params:, topic:, author:, guardian:)
    return true if params.author_name.blank?
    return false if author.nil?
    return true if author.is_a?(User)
    current = Blog::Publication.for_topic(topic).editorial_metadata["author_group_id"]
    author.id.to_s == current.to_s || guardian.can_see_group?(author)
  end

  def can_edit_article(guardian:, topic:)
    guardian.can_edit_blog_topic?(Blog::Publication.for_topic(topic).editable_topic)
  end

  def can_edit_locked_article(guardian:, publication:)
    guardian.can_edit_blog_topic?(publication.editable_topic)
  end

  def save_metadata(publication:)
    publication.save!
  end

  def log_metadata_change(guardian:, publication:)
    StaffActionLogger.new(guardian.user).log_custom(
      "blog_metadata",
      topic_id: publication.topic_id,
      path: publication.editorial_metadata["path"],
    )
  end
end
