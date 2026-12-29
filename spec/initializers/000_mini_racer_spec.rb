# frozen_string_literal: true

RSpec.describe "MiniRacer" do
  it "throws when JavaScript generates code from strings" do
    [AssetProcessor, PrettyText].each do |owner|
      ["eval('1')", "new Function('return 1')"].each do |script|
        expect { owner.v8.eval(script) }.to raise_error(
          MiniRacer::RuntimeError,
          /Code generation from strings disallowed/,
        )
      end
    end
  end
end
