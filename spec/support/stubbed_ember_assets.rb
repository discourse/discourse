# frozen_string_literal: true

module StubbedEmberAssets
  def with_stubbed_assets
    @stubbed_assets = { import_map: {}, script_chunks: {} }
    yield
  ensure
    @stubbed_assets = nil
  end

  def read_manifest!(...)
    super unless @stubbed_assets
  end

  def script_chunks(...)
    @stubbed_assets ? @stubbed_assets[:script_chunks] : super
  end

  def import_map
    @stubbed_assets ? @stubbed_assets[:import_map] : super
  end
end

EmberAssets.singleton_class.prepend(StubbedEmberAssets)

RSpec.configure do |config|
  config.around(:each) do |example|
    if example.metadata[:type] == :system || example.metadata[:real_ember_assets]
      example.run
    else
      EmberAssets.with_stubbed_assets { example.run }
    end
  end
end
