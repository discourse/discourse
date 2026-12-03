# frozen_string_literal: true

module DiscourseAi
  # Authoring API for a user's own artifacts. Site-wide management lives in
  # Admin::AiArtifactsController; rendering lives in AiBot::ArtifactsController.
  class ArtifactsController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    requires_login

    SOURCE_FIELDS = %i[html css js].freeze
    POSITIVE_INTEGER = /\A[1-9]\d{0,9}\z/
    NONNEGATIVE_INTEGER = /\A\d{1,9}\z/
    MAX_WRITES_PER_MINUTE = 20

    before_action { guardian.ensure_can_author_ai_artifacts! }

    def create
      attrs = artifact_params(:post_id, :name, *SOURCE_FIELDS)
      post_id = integer_param(attrs, :post_id, POSITIVE_INTEGER)
      raise Discourse::InvalidParameters.new(:name) if attrs[:name].blank?

      post = Post.find_by(id: post_id)
      raise Discourse::NotFound if !guardian.can_create_ai_artifact_on?(post)
      rate_limit_writes!

      artifact =
        AiArtifact.new(user: current_user, post: post, **attrs.slice(:name, *SOURCE_FIELDS))
      if artifact.save
        render json: serialize(artifact, nil), status: :created
      else
        render_json_error artifact
      end
    end

    def show
      artifact = find_artifact
      render json: serialize(artifact, artifact.latest_version)
    end

    def create_version
      artifact = find_artifact
      attrs = artifact_params(:base_version, *SOURCE_FIELDS)
      base_version = integer_param(attrs, :base_version, NONNEGATIVE_INTEGER)
      changes = attrs.slice(*SOURCE_FIELDS)
      raise Discourse::InvalidParameters.new(:ai_artifact) if changes.empty?
      rate_limit_writes!

      version = artifact.revise!(guardian: guardian, base_version: base_version, changes: changes)
      render json: serialize(artifact, version), status: :created
    rescue AiArtifact::StaleVersionError
      render_json_error I18n.t("discourse_ai.ai_artifact.stale_version"), status: 409
    rescue ActiveRecord::RecordInvalid => e
      render_json_error e.record
    end

    private

    def find_artifact
      artifact = AiArtifact.find_by(id: params[:id])
      raise Discourse::NotFound if !guardian.can_edit_ai_artifact?(artifact)
      artifact
    end

    # Rejects rather than drops unknown keys (user_id, metadata, ...) and nested values,
    # and requires string source fields.
    def artifact_params(*keys)
      permitted = params.expect(ai_artifact: keys)
      if permitted.keys.size != params[:ai_artifact].keys.size
        raise Discourse::InvalidParameters.new(:ai_artifact)
      end

      attrs = permitted.to_h.symbolize_keys
      attrs
        .slice(:name, *SOURCE_FIELDS)
        .each { |key, value| raise Discourse::InvalidParameters.new(key) if !value.is_a?(String) }
      attrs
    end

    def integer_param(attrs, key, format)
      value = attrs[key]
      value = value.to_s if value.is_a?(Integer)
      raise Discourse::InvalidParameters.new(key) if !value.is_a?(String) || !value.match?(format)
      value.to_i
    end

    def rate_limit_writes!
      RateLimiter.new(
        current_user,
        "author-ai-artifact",
        MAX_WRITES_PER_MINUTE,
        1.minute,
        apply_limit_to_staff: true,
      ).performed!
    end

    def serialize(artifact, version)
      source = version || artifact
      number = version&.version_number || 0

      {
        id: artifact.id,
        name: artifact.name,
        version: number,
        html: source.html,
        css: source.css,
        js: source.js,
        shortcode: artifact.shortcode(number),
      }
    end
  end
end
