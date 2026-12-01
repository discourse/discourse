# frozen_string_literal: true

module AdPlugin
  class HouseCreativesController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    def show
      render json: HouseAdSetting.settings_and_ads(guardian)
    end
  end
end
