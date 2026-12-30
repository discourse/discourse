# frozen_string_literal: true

class InlineOneboxController < ApplicationController
  MAX_URLS_LIMIT = 10

  requires_login

  def show
    urls = params[:urls] || []

    if urls.size > MAX_URLS_LIMIT
      render json: failed_json.merge(errors: [I18n.t("inline_oneboxer.too_many_urls")]),
             status: :payload_too_large
      return
    end

    current_user_id = current_user.id
    preview_guardian = guardian

    if InlineOneboxer.is_previewing?(current_user_id)
      response.headers["Retry-After"] = "60"
      render json: failed_json.merge(errors: [I18n.t("inline_oneboxer.concurrency_not_allowed")]),
             status: :too_many_requests
      return
    end

    hijack do
      InlineOneboxer.preview!(current_user_id)

      previews =
        DiscoursePluginRegistry.apply_modifier(:onebox_previews, {}, urls, preview_guardian, false)
      response.headers["Cache-Control"] = "no-store" if previews.present?
      oneboxes =
        InlineOneboxer.new(
          urls.reject { |url| previews.key?(url) },
          user_id: current_user.id,
          category_id: params[:category_id].to_i,
          topic_id: params[:topic_id].to_i,
        ).process

      InlineOneboxer.finish_preview!(current_user_id)
      if previews.present?
        previews = oneboxes.index_by { |onebox| onebox[:url] }.merge(previews)
        oneboxes = urls.filter_map { |url| previews[url] }
      end
      render json: { "inline-oneboxes" => oneboxes }
    end
  end
end
