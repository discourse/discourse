# frozen_string_literal: true

class AiArtifact < ActiveRecord::Base
  class StaleVersionError < StandardError
    def message = I18n.t("discourse_ai.ai_artifact.stale_version")
  end

  has_many :versions, class_name: "AiArtifactVersion", dependent: :destroy
  has_many :key_values, class_name: "AiArtifactKeyValue", dependent: :destroy
  has_many :shares, class_name: "AiArtifactShare", dependent: :destroy
  belongs_to :user
  belongs_to :post
  validates :name, length: { maximum: 255 }
  validates :html, length: { maximum: 65_535 }
  validates :css, length: { maximum: 65_535 }
  validates :js, length: { maximum: 65_535 }

  ALLOWED_CDN_SOURCES = %w[
    https://cdn.jsdelivr.net
    https://cdnjs.cloudflare.com
    https://unpkg.com
    https://ajax.googleapis.com
    https://d3js.org
    https://code.jquery.com
    https://esm.sh
  ]

  def self.enabled?
    SiteSetting.discourse_ai_enabled && SiteSetting.ai_artifact_security.in?(%w[lax hybrid strict])
  end

  def self.artifact_version_attribute(version)
    if version
      "data-artifact-version='#{version}'"
    else
      ""
    end
  end

  def self.iframe_for(id, version = nil)
    <<~HTML
      <div class='ai-artifact'>
        <iframe src='#{url(id, version)}' frameborder="0" height="100%" width="100%"></iframe>
        <div class='ai-artifact-controls'>
          <a href='#{url(id, version)}' class='link-artifact' target='_blank'>#{I18n.t("discourse_ai.ai_artifact.link")}</a>
          <a href class='copy-embed' data-artifact-id="#{id}" #{artifact_version_attribute(version)} data-url="#{url(id, version)}">#{I18n.t("discourse_ai.ai_artifact.copy_embed")}</a>
        </div>
      </div>
    HTML
  end

  def self.url(id, version = nil)
    url = Discourse.base_url + "/discourse-ai/ai-bot/artifacts/#{id}"
    if version
      "#{url}/#{version}"
    else
      url
    end
  end

  def self.embed_url(id, version = nil)
    path = "#{Discourse.base_url}/discourse-ai/ai-bot/artifacts/#{id}"
    version ? "#{path}/#{version}/embed" : "#{path}/embed"
  end

  def self.share_publicly(id:, post:)
    artifact = AiArtifact.find_by(id: id)
    if artifact&.post&.topic&.id == post.topic.id
      artifact.metadata ||= {}
      artifact.metadata[:public] = true
      artifact.save!
    end
  end

  def self.unshare_publicly(id:)
    artifact = AiArtifact.find_by(id: id)
    artifact&.update!(metadata: { public: false })
  end

  def url
    self.class.url(id)
  end

  def shortcode(version_number = nil)
    version = %( version="#{version_number}") if version_number && !version_number.zero?
    %([ai-artifact id="#{id}"#{version}])
  end

  # Fields that are nil or omitted carry over from the latest version. Locking serializes
  # version numbering across writers; pass `base_version` to also reject stale edits.
  def create_new_version(base_version: nil, guardian: nil, change_description: nil, **changes)
    with_lock do
      raise Discourse::NotFound if guardian && !guardian.can_edit_ai_artifact?(self)
      latest = latest_version
      latest_number = latest&.version_number || 0
      raise StaleVersionError if base_version && base_version != latest_number

      source = latest || self
      versions.create!(
        version_number: latest_number + 1,
        change_description: change_description,
        **{ html: source.html, css: source.css, js: source.js }.merge(changes.compact),
      )
    end
  end

  def latest_version
    versions.order(version_number: :desc).first
  end

  def available_to?(guardian)
    return false if !self.class.enabled?

    source_post = Post.find_by(id: post_id)
    return false if source_post.blank? || source_post.topic.blank?

    return true if public? && covered_by_public_conversation_share?(source_post)

    guardian.can_see?(source_post)
  end

  def publicly_embeddable?
    return false if !self.class.enabled?

    source_post = Post.find_by(id: post_id)
    topic = source_post&.topic
    return false if !topic || source_post.deleted_at || topic.deleted_at
    return true if Guardian.new(nil).can_see?(source_post)
    return false if !public?

    covered_by_public_conversation_share?(source_post)
  end

  def public?
    metadata&.dig("public") == true
  end

  private

  def covered_by_public_conversation_share?(source_post)
    conversation = SharedAiConversation.find_by(target: source_post.topic)
    conversation&.publishes_artifact?(id) && conversation.publicly_visible?
  end
end

# == Schema Information
#
# Table name: ai_artifacts
#
#  id         :bigint           not null, primary key
#  css        :string(65535)
#  html       :string(65535)
#  js         :string(65535)
#  metadata   :jsonb
#  name       :string(255)      not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  post_id    :integer          not null
#  user_id    :integer          not null
#
