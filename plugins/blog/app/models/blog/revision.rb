# frozen_string_literal: true

module ::Blog
  class Revision < ActiveRecord::Base
    self.table_name = "blog_revisions"
    # Based on Ghost's reading time (WordPress's default is lower).
    WORDS_PER_MINUTE = 275

    belongs_to :publication
    belongs_to :source_topic, class_name: "Topic"
    belongs_to :creator, class_name: "User"
    belongs_to :approver, class_name: "User", optional: true
    has_many :upload_references, as: :target, dependent: :destroy
    after_create :retain_uploads
    attr_readonly :data, :publication_id, :source_topic_id, :creator_id

    def self.capture(publication, source)
      post = source.first_post
      metadata = publication.editorial_metadata
      cover = Upload.find_by(id: metadata["cover_upload_id"]) if metadata["cover_upload_id"]
      author = User.find_by(id: metadata["author_user_id"]) if metadata["author_user_id"]
      metadata.merge(
        "title" => source.title,
        "raw" => post.raw,
        "cooked" => post.cooked,
        "author_name" => author_name(author || source.user),
        "co_authors" => co_author_credits(metadata["co_author_ids"]),
        # An explicit cover is also the card and social image.
        "image_url" => image_url_for(cover || source.image_upload),
        "cover_upload_id" => cover&.id,
        "cover_width" => cover&.width,
        "cover_height" => cover&.height,
        "tags" => source.tags.visible(Guardian.new).pluck(:name),
      )
    end

    def self.author_name(author)
      return author.full_name.presence || author.name if author.is_a?(Group)
      return author&.username if !SiteSetting.enable_names?
      author&.name.presence || author&.username
    end

    # Names are kept as they were at publishing, like the main author's.
    def self.co_author_credits(ids)
      users = User.where(id: ids).index_by(&:id)
      Array(ids).filter_map do |id|
        user = users[id]
        { "user_id" => id, "name" => author_name(user) } if user
      end
    end

    # A group keeps its name's case: the database decides what matches it.
    def self.author_path(author)
      handle = author.is_a?(Group) ? author.name : author.username_lower
      "/author/#{UrlHelper.encode_component(handle)}"
    end

    # A group without a flair image gets the avatar a user of that name would.
    def self.author_avatar_url(author, size:)
      template =
        if author.is_a?(Group)
          author.flair_upload&.url || User.default_template(author.name)
        else
          author.avatar_template
        end
      UrlHelper.absolute(template.gsub("{size}") { size.to_s })
    end

    def self.image_url_for(upload)
      upload && !upload.secure? ? upload.url : ""
    end

    def self.word_count(cooked)
      PrettyText.excerpt(cooked.to_s, 100_000, strip_tags: true).split.size
    end

    def title
      data["title"]
    end

    def page?
      data["page"].present?
    end

    def co_author_ids
      Array(data["co_authors"]).pluck("user_id")
    end

    def author_user_id
      data["author_user_id"]
    end

    def author_group_id
      data["author_group_id"]
    end

    # Every user a byline looks up: a chosen author and the co-authors.
    def credited_user_ids
      [author_user_id, *co_author_ids].compact
    end

    # The author first, then co-authors, as [author, name] pairs. Articles imported
    # without a known author belong to the system user, which isn't credited.
    def authors(owner, users: nil, groups: nil)
      users ||= User.where(id: credited_user_ids).index_by(&:id)
      co_authors =
        Array(data["co_authors"]).map { |credit| [users[credit["user_id"]], credit["name"]] }
      credits =
        [author(owner, users, groups), *co_authors].select do |credited, _|
          credited.is_a?(Group) || credited&.human?
        end
      return credits if SiteSetting.enable_names?
      credits.map { |credited, _| [credited, Revision.author_name(credited)] }
    end

    def cooked
      data["cooked"]
    end

    def reading_minutes
      words = data["word_count"] || Revision.word_count(cooked)
      [(words.to_f / WORDS_PER_MINUTE).round, 1].max
    end

    def raw
      data["raw"]
    end

    def public_tags
      Tag.visible(Guardian.new).where(name: data["tags"])
    end

    def absolute_image_url
      url = data["image_url"]
      UrlHelper.absolute(url) if url.present?
    end

    def cover?
      data["cover_upload_id"].present? && data["image_url"].present?
    end

    private

    # A group stands in for the owner under its current name, so renaming it reaches
    # every article. A person keeps the name they were published under. A chosen author
    # who has since been deleted gives way to the owner.
    def author(owner, users, groups)
      group = author_group(groups)
      return group, Revision.author_name(group) if group
      return owner, data["author_name"] if !author_user_id
      chosen = users[author_user_id]
      chosen ? [chosen, data["author_name"]] : [owner, Revision.author_name(owner)]
    end

    def author_group(groups)
      return if !author_group_id
      groups ? groups[author_group_id] : Group.find_by(id: author_group_id)
    end

    def retain_uploads
      UploadReference.ensure_exist!(
        upload_ids: [*Upload.extract_upload_ids(raw), data["cover_upload_id"]],
        target: self,
      )
    end
  end
end

# == Schema Information
#
# Table name: blog_revisions
#
#  id              :bigint           not null, primary key
#  approved_at     :datetime
#  data            :jsonb            not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  approver_id     :bigint
#  creator_id      :bigint           not null
#  publication_id  :bigint           not null
#  source_topic_id :bigint           not null
#
# Indexes
#
#  index_blog_revisions_on_publication_id_and_id  (publication_id,id)
#
