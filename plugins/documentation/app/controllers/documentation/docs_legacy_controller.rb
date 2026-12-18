# frozen_string_literal: true

module ::Documentation
  class DocsLegacyController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    skip_before_action :check_xhr, only: %i[redirect_url]

    def redirect_url
      return redirect_to_homepage if params[:topic].blank?
      raise Discourse::NotFound unless params[:topic].to_s.match?(/\A\d+\z/)

      topic = Topic.find_by(id: params[:topic])
      begin
        guardian.ensure_can_see!(topic)
      rescue Discourse::InvalidAccess => ex
        raise(SiteSetting.detailed_404 ? ex : Discourse::NotFound)
      end

      url = topic.relative_url
      url += ".json" if request.format.json?
      redirect_to with_query_params(url)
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

      redirect_to with_query_params(homepage), allow_other_host:
    end

    def with_query_params(url)
      query_parameters = request.query_parameters.except(:topic)
      return url if query_parameters.empty?

      base, marker, fragment = url.partition("#")
      separator = base.include?("?") ? "&" : "?"
      "#{base}#{separator}#{Rack::Utils.build_nested_query(query_parameters)}#{marker}#{fragment}"
    end
  end
end
