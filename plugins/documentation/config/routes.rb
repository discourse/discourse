# frozen_string_literal: true

Documentation::Engine.routes.draw do
  scope GlobalSetting.docs_path do
    get "/" => "docs_legacy#redirect_url", :constraints => ::Documentation::DocsLegacyConstraint.new
    get ".json" => "docs_legacy#redirect_url",
        :constraints => ::Documentation::DocsLegacyConstraint.new
  end

  get "knowledge-explorer" => "docs_legacy#redirect_url",
      :constraints => ::Documentation::DocsLegacyConstraint.new

  post "/documentation/indexes/:category_id/unindexed_topics" => "indexes#unindexed_topics"
  put "/documentation/indexes/:category_id" => "indexes#update"

  # Existing clients can still call the standalone plugin's URLs.
  post "/doc-categories/indexes/:category_id/unindexed_topics" => "indexes#unindexed_topics"
  put "/doc-categories/indexes/:category_id" => "indexes#update"
end

Discourse::Application.routes.draw { mount ::Documentation::Engine, at: "/" }
