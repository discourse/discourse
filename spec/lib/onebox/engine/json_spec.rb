# frozen_string_literal: true

RSpec.describe Onebox::Engine::JSON do
  before do
    @link = "http://stackoverflow.com"
    stub_request(:get, @link).to_return(
      status: 200,
      body: onebox_response("stackexchange-question"),
    )
  end

  describe "#raw" do
    class OneboxEngineJSON
      include Onebox::Engine
      include Onebox::Engine::JSON

      def initialize(link)
        @url = link
        @options = {}
      end

      def parse
        raw
      end
    end

    it "returns a hash" do
      object = OneboxEngineJSON.new(@link).parse
      expect(object).to be_a(Hash)
    end
  end
end
