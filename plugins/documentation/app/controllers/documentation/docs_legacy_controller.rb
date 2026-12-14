# frozen_string_literal: true

module ::Documentation
  class DocsLegacyController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    skip_before_action :check_xhr, only: %i[redirect_url]

    def redirect_url
      # if there is a `topic` parameter provided. try to redirect to the corresponding topic
      if params.include?(:topic)
        topic = Topic.find_by(id: params[:topic].to_i)
        begin
          guardian.ensure_can_see!(topic)
        rescue Discourse::InvalidAccess => ex
          raise(SiteSetting.detailed_404 ? ex : Discourse::NotFound)
        end

        url = topic.relative_url
        url += ".json" if request.format.json?

        redirect_to "#{url}#{prepare_url_query_params}"
        return
      end

      redirect_to_homepage
    end

    private

    def redirect_to_homepage
      homepage = SiteSetting.documentation_homepage
      raise Discourse::NotFound if homepage.blank?

      allow_other_host = homepage.match?(%r{\A(?:https?:)?//}i)
      if !allow_other_host && homepage.start_with?("/")
        base_path = Discourse.base_path
        local_path = homepage.split(/[?#]/, 2).first
        unless local_path == base_path || local_path.start_with?("#{base_path}/")
          homepage = path(homepage)
        end
      end

      redirect_to "#{homepage}#{prepare_url_query_params}", allow_other_host:
    end

    def prepare_url_query_params
      query_parameters = request.query_parameters.except(:topic)
      return "" if query_parameters.empty?

      "?#{Rack::Utils.build_nested_query(query_parameters)}"
    end
  end
end
